defmodule Orbital.OrbitData.OmmElements do
  @moduledoc false
  alias Orbital.Ccsds.{Epoch, Omm, Segment, Header, Omm.GpWriter}
  alias Orbital.Foundation.{Frame, CalendarTime}
  alias Orbital.OrbitData.EncodeError
  defp known("UNKNOWN"), do: nil
  defp known(x), do: x
  defp drag(t, false), do: check(is_number(t["BSTAR"]), "BSTAR")

  defp drag(t, true) do
    with :ok <- check(is_number(t["BTERM"]), "BTERM"), do: check(is_number(t["AGOM"]), "AGOM")
  end

  def read(%Omm{segments: segments, header: h}, index, mod, xp)
      when is_integer(index) and index >= 0 do
    case Enum.at(segments, index) do
      %Segment{} = segment -> read_segment(segment, h.version, mod, xp)
      _ -> {:error, :missing_segment}
    end
  end

  def read(_, _, _, _), do: {:error, :invalid_segment}

  defp read_segment(%Segment{metadata: meta, blocks: blocks}, version, mod, xp) do
    mean = Map.get(blocks, :mean, %{})
    tle = Map.get(blocks, :tle, %{})
    type = Map.get(tle, "EPHEMERIS_TYPE", 0)

    with :ok <-
           allowed(meta, "MEAN_ELEMENT_THEORY", if(xp, do: ["SGP4-XP"], else: ~w(SGP4 SGP/SGP4))),
         :ok <- check(not xp or version == "3.0", "CCSDS_OMM_VERS"),
         :ok <- allowed(meta, "CENTER_NAME", ["EARTH"]),
         :ok <- allowed(meta, "REF_FRAME", ["TEME"]),
         :ok <- allowed(meta, "TIME_SYSTEM", ["UTC"]),
         :ok <- check(is_nil(meta["REF_FRAME_EPOCH"]), "REF_FRAME_EPOCH"),
         :ok <- check(if(xp, do: type == 4, else: type in [0, 2]), "EPHEMERIS_TYPE"),
         :ok <-
           check(
             is_integer(tle["NORAD_CAT_ID"]) and tle["NORAD_CAT_ID"] in 0..999_999_999,
             "NORAD_CAT_ID"
           ),
         :ok <-
           check(
             is_number(mean["MEAN_MOTION"]) and mean["MEAN_MOTION"] > 0 and
               is_nil(mean["SEMI_MAJOR_AXIS"]),
             "MEAN_MOTION"
           ),
         :ok <- validate_mean(mean),
         :ok <- drag(tle, xp),
         :ok <- check(is_binary(mean["EPOCH"]), "EPOCH"),
         {:ok, epoch} <- Epoch.to_epoch(mean["EPOCH"], "UTC") do
      common = %{
        catalog_number: tle["NORAD_CAT_ID"],
        international_designator: known(meta["OBJECT_ID"]),
        object_name: known(meta["OBJECT_NAME"]),
        classification: Map.get(tle, "CLASSIFICATION_TYPE", "U"),
        element_set_number: tle["ELEMENT_SET_NO"],
        revolution_number: tle["REV_AT_EPOCH"],
        ephemeris_type: type,
        epoch: epoch,
        inclination_deg: mean["INCLINATION"],
        raan_deg: mean["RA_OF_ASC_NODE"],
        eccentricity: mean["ECCENTRICITY"],
        argument_of_perigee_deg: mean["ARG_OF_PERICENTER"],
        mean_anomaly_deg: mean["MEAN_ANOMALY"],
        mean_motion_rev_per_day: mean["MEAN_MOTION"],
        mean_motion_dot_over_2: tle["MEAN_MOTION_DOT"]
      }

      specific =
        if xp,
          do: %{bterm: tle["BTERM"], agom: tle["AGOM"]},
          else: %{bstar: tle["BSTAR"], mean_motion_ddot_over_6: tle["MEAN_MOTION_DDOT"]}

      {:ok, struct!(mod, Map.merge(common, specific))}
    end
  end

  defp validate_mean(mean) do
    Enum.reduce_while(
      [
        {"INCLINATION", 180},
        {"RA_OF_ASC_NODE", 360},
        {"ARG_OF_PERICENTER", 360},
        {"MEAN_ANOMALY", 360},
        {"ECCENTRICITY", 1}
      ],
      :ok,
      fn {key, max}, _ ->
        value = mean[key]

        if is_number(value) and value >= 0 and value <= max and
             (key != "ECCENTRICITY" or value < 1),
           do: {:cont, :ok},
           else: {:halt, {:error, {:invalid_field, key}}}
      end
    )
  end

  defp allowed(fields, key, values), do: check(fields[key] in values, key)
  defp check(true, _), do: :ok
  defp check(false, key), do: {:error, {:invalid_field, key}}
  @meta ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME TIME_SYSTEM MEAN_ELEMENT_THEORY)
  @mean ~w(EPOCH MEAN_MOTION ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER MEAN_ANOMALY)
  @tle ~w(EPHEMERIS_TYPE CLASSIFICATION_TYPE NORAD_CAT_ID ELEMENT_SET_NO REV_AT_EPOCH BSTAR MEAN_MOTION_DOT MEAN_MOTION_DDOT)
  @xp ~w(EPHEMERIS_TYPE CLASSIFICATION_TYPE NORAD_CAT_ID ELEMENT_SET_NO REV_AT_EPOCH BTERM MEAN_MOTION_DOT AGOM)

  def build(e, opts, xp) do
    with {:ok, {h, missing, _, _}} <- prepare(opts, xp, false) do
      unless e.frame == Frame.teme(), do: fail(:frame, "REF_FRAME", e.frame, :unsupported_frame)

      epoch =
        case e.epoch do
          %Orbital.Foundation.Epoch{scale: :utc, seconds: s, femtoseconds: fs}
          when is_integer(s) and fs in 0..999_999_999_999_999 ->
            timestamp(s, fs)

          x ->
            fail(:epoch, "EPOCH", x, :invalid_epoch)
        end

      {meta, mean, tle} = values(e, epoch, h.version, missing, xp)
      blocks = %{mean: fields(@mean, mean), tle: fields(if(xp, do: @xp, else: @tle), tle)}
      {:ok, %Omm{header: h, segments: [%Segment{metadata: fields(@meta, meta), blocks: blocks}]}}
    end
  catch
    %EncodeError{} = err -> {:error, err}
  end

  defp fields(keys, tuple),
    do:
      for(
        {key, value} <- Enum.zip(keys, Tuple.to_list(tuple)),
        not is_nil(value),
        into: %{},
        do: {key, value}
      )

  def prepare(opts, xp, batch) do
    options = Keyword.validate!(opts, header: nil, missing: :error, format: :kvn)
    h = options[:header]
    missing = options[:missing]

    unless missing in [:error, :zero] and options[:format] in [:kvn, :xml],
      do: raise(ArgumentError, "invalid OMM options")

    unless is_struct(h, Header), do: fail(:header, "header", h, :missing)

    unless h.version in ["2.0", "3.0"] and (not xp or h.version == "3.0"),
      do: fail(:version, "CCSDS_OMM_VERS", h.version, :unsupported_version)

    if batch and h.message_id != nil,
      do: fail(:message_id, "MESSAGE_ID", h.message_id, :invalid_combination)

    if h.message_for != nil,
      do: fail(:message_for, "MESSAGE_FOR", h.message_for, :invalid_combination)

    text(h.creation_date, :creation_date, "CREATION_DATE")
    text(h.originator, :originator, "ORIGINATOR")
    if h.message_id != nil, do: text(h.message_id, :message_id, "MESSAGE_ID")
    if h.classification != nil, do: text(h.classification, :classification, "CLASSIFICATION")
    unless is_list(h.comments), do: fail(:comments, "COMMENT", h.comments)
    for comment <- h.comments, do: text(comment, :comments, "COMMENT")

    case GpWriter.prepare(h, options[:format]) do
      {:ok, plan, wrapper} ->
        {:ok, {h, missing, plan, wrapper}}

      {:error, error} ->
        key =
          case error.keyword do
            "CREATION_DATE" -> :creation_date
            "MESSAGE_ID" -> :message_id
            "CLASSIFICATION" -> :classification
            _ -> :header
          end

        fail(key, error.keyword, Map.get(h, key), error.reason)
    end
  catch
    %EncodeError{} = err -> {:error, err}
  end

  def row(e, s, fs, {h, missing, plan, _}) do
    {meta, mean, tle} = values(e, timestamp(s, fs), h.version, missing, false)
    {:ok, GpWriter.member(plan, meta, mean, tle)}
  catch
    %EncodeError{} = err -> {:error, err}
  end

  @origin :calendar.datetime_to_gregorian_seconds({{2000, 1, 1}, {12, 0, 0}})
  @limit :calendar.datetime_to_gregorian_seconds({{10000, 1, 1}, {0, 0, 0}})
  defp timestamp(s, fs) do
    unless (s + @origin) in 0..(@limit - 1), do: fail(:epoch, "EPOCH", {s, fs}, :out_of_range)
    {:ok, time} = CalendarTime.render(s, fs, false, :utc, [], nil)
    time
  end

  defp values(e, epoch, v, missing, xp) do
    theory =
      cond do
        xp -> "SGP4-XP"
        v == "2.0" -> "SGP/SGP4"
        true -> "SGP4"
      end

    meta =
      {identifier(e.object_name, :object_name, "OBJECT_NAME"),
       identifier(e.international_designator, :international_designator, "OBJECT_ID"), "EARTH",
       "TEME", "UTC", theory}

    unless e.catalog_number in 0..999_999_999,
      do: fail(:catalog_number, "NORAD_CAT_ID", e.catalog_number)

    unless (xp and e.ephemeris_type === 4) or (not xp and e.ephemeris_type in [0, 2]),
      do: fail(:ephemeris_type, "EPHEMERIS_TYPE", e.ephemeris_type, :unsupported_ephemeris_type)

    class = text(e.classification, :classification, "CLASSIFICATION_TYPE")
    set = e.element_set_number
    rev = e.revolution_number

    unless set in 0..9999 or (set == nil and v == "3.0"),
      do: fail(:element_set_number, "ELEMENT_SET_NO", set)

    unless (is_integer(rev) and rev >= 0 and byte_size(Integer.to_string(rev)) <= 239) or
             (rev == nil and v == "3.0"),
           do: fail(:revolution_number, "REV_AT_EPOCH", rev)

    n = real(e.mean_motion_rev_per_day, :mean_motion_rev_per_day, "MEAN_MOTION")
    unless n > 0, do: fail(:mean_motion_rev_per_day, "MEAN_MOTION", n)
    ecc = e.eccentricity
    unless is_number(ecc) and ecc >= 0 and ecc < 1, do: fail(:eccentricity, "ECCENTRICITY", ecc)

    mean =
      {epoch, n, ecc, angle(e.inclination_deg, 180, :inclination_deg, "INCLINATION"),
       angle(e.raan_deg, 360, :raan_deg, "RA_OF_ASC_NODE"),
       angle(e.argument_of_perigee_deg, 360, :argument_of_perigee_deg, "ARG_OF_PERICENTER"),
       angle(e.mean_anomaly_deg, 360, :mean_anomaly_deg, "MEAN_ANOMALY")}

    dot =
      derivative(e.mean_motion_dot_over_2, :mean_motion_dot_over_2, "MEAN_MOTION_DOT", missing)

    {drag, last} =
      if xp do
        {real(e.bterm, :bterm, "BTERM"), real(e.agom, :agom, "AGOM")}
      else
        {real(e.bstar, :bstar, "BSTAR"),
         derivative(
           e.mean_motion_ddot_over_6,
           :mean_motion_ddot_over_6,
           "MEAN_MOTION_DDOT",
           missing
         )}
      end

    {meta, mean, {e.ephemeris_type, class, e.catalog_number, set, rev, drag, dot, last}}
  end

  defp angle(x, max, _, _) when is_number(x) and x >= 0 and x <= max, do: x
  defp angle(x, _, k, key), do: fail(k, key, x)
  defp derivative(nil, _, _, :zero), do: 0.0
  defp derivative(x, k, key, _), do: real(x, k, key)
  defp real(x, _, _) when is_float(x) or x in -9_007_199_254_740_992..9_007_199_254_740_992, do: x
  defp real(x, k, key), do: fail(k, key, x)
  defp identifier(nil, _, _), do: "UNKNOWN"
  defp identifier("UNKNOWN", k, key), do: fail(k, key, "UNKNOWN", :reserved_value)
  defp identifier(x, k, key), do: text(x, k, key)

  defp text(x, k, key) do
    unless is_binary(x) and byte_size(x) > 0 and byte_size(x) + byte_size(key) + 3 <= 254 and
             :binary.first(x) != 32 and :binary.last(x) != 32 and printable(x),
           do: fail(k, key, x)

    x
  end

  defp printable(<<>>), do: true
  defp printable(<<x, r::binary>>) when x in 32..126, do: printable(r)
  defp printable(_), do: false

  defp fail(k, key, x, reason \\ :invalid_value),
    do:
      throw(%EncodeError{
        field: k,
        keyword: key,
        value: x,
        reason: if(is_nil(x), do: :missing, else: reason)
      })
end
