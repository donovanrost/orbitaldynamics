defmodule Orbital.Ccsds.Odm.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Segment, Covariance, ParseError, Number}
  alias Orbital.Ccsds.Odm.Fields

  defstruct [
    :type,
    :version,
    :header,
    :segment,
    :group,
    :line,
    :scale,
    :span,
    profile: :strict,
    deviations: [],
    segments: [],
    batches: [],
    buffered: 0,
    values: %{},
    pending: [],
    comments: [],
    mode: :head,
    units: %{},
    row: 0
  ]

  @required_meta ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME TIME_SYSTEM)

  def new(type, version, line) do
    unless version in ["2.0", "3.0"], do: ParseError.fail(:unsupported_version, line, version)
    %__MODULE__{type: type, version: version, segment: %Segment{}, group: :header, line: line}
  end

  def comment(s, text), do: %{s | pending: [:binary.copy(text) | s.pending]}

  def start_meta(%{type: :oem, mode: mode} = s, line) when mode in [:head, :data, :after_cov] do
    # Comments between segments precede the next metadata.
    pending = s.pending
    s = %{s | pending: []} |> close_group()
    s = if mode == :head, do: s, else: finish_segment(s, line)
    %{s | segment: %Segment{}, group: :metadata, pending: pending, mode: :meta, line: line}
  end

  def start_meta(_, line), do: ParseError.fail(:unexpected_block, line, "META_START")

  def stop_meta(%{mode: :meta} = s, line) do
    s = close_group(s)
    %{s | mode: :data, group: :samples, line: line}
  end

  def stop_meta(_, line), do: ParseError.fail(:unexpected_block, line, "META_STOP")

  def start_cov(%{mode: :data} = s, line),
    do: %{close_group(s) | mode: :cov, group: :covariance, line: line, row: 0}

  def start_cov(_, line), do: ParseError.fail(:unexpected_block, line, "COVARIANCE_START")
  def stop_cov(%{mode: :cov} = s, line), do: %{close_group(s) | mode: :after_cov, line: line}
  def stop_cov(_, line), do: ParseError.fail(:unexpected_block, line, "COVARIANCE_STOP")

  def put(s, key, text, unit, line, context \\ nil) do
    group = if s.mode == :cov and key == "EPOCH", do: :covariance, else: Fields.group(s.type, key)
    unless group, do: ParseError.fail(:unknown_keyword, line, key)
    if context && context != group, do: ParseError.fail(:unexpected_block, line, key)

    if s.type == :oem and
         {s.mode, group} not in [{:head, :header}, {:meta, :metadata}, {:cov, :covariance}],
       do: ParseError.fail(:unexpected_block, line, key)

    repeat =
      (group == :maneuver and key == "MAN_EPOCH_IGNITION") or
        (group == :covariance and key == "EPOCH")

    s =
      cond do
        group != s.group ->
          transition(s, group, line)

        repeat and Map.has_key?(s.values, key) ->
          %{close_group(s) | group: group, row: 0, line: line}

        true ->
          s
      end

    if group == :user do
      name = String.replace_prefix(key, "USER_DEFINED_", "")
      validate_user_name(name, line)
      if unit || text == "", do: ParseError.fail(:invalid_value, line, key)
      update_in(attach_comments(s).segment.user_defined, &[{name, :binary.copy(text)} | &1])
    else
      if Map.has_key?(s.values, key), do: ParseError.fail(:duplicate_keyword, line, key)
      {s, val} = value(s, key, text, unit, line, context)
      s = if unit && group == :covariance, do: put_in(s.units[key], unit), else: s
      %{attach_comments(s) | values: Map.put(s.values, key, val)}
    end
  end

  defp value(%{profile: :gp_producer} = s, key, "", nil, line, _)
       when key in ~w(CREATION_DATE ORIGINATOR OBJECT_NAME OBJECT_ID) do
    {note(s, :blank_mandatory_value, key, line), nil}
  end

  defp value(%{type: :omm} = s, key, text, unit, line, context) do
    syntax = if context, do: :xml, else: s.profile

    case Fields.value(key, text, unit, line, s.version, syntax) do
      {:leading_decimal_point, val} -> {note(s, :leading_decimal_point, key, line), val}
      val -> {s, val}
    end
  end

  defp value(s, k, t, u, l, _), do: {s, Fields.value(k, t, u, l, s.version)}

  defp note(s, kind, key, line),
    do: %{s | deviations: [%{kind: kind, keyword: :binary.copy(key), line: line} | s.deviations]}

  defp validate_user_name(name, line) do
    unless is_binary(name) and Regex.match?(~r/\A[A-Z0-9_]+\z/, name),
      do: ParseError.fail(:invalid_value, line, "USER_DEFINED")
  end

  defp transition(s, group, line) do
    order = Fields.blocks(s.type)

    if Enum.find_index(order, &(&1 == group)) < Enum.find_index(order, &(&1 == s.group)),
      do: ParseError.fail(:unexpected_block, line, group)

    %{close_group(s) | group: group, line: line}
  end

  defp attach_comments(%{pending: []} = s), do: s
  defp attach_comments(s), do: %{s | comments: s.pending ++ s.comments, pending: []}

  def raw(%{mode: :data} = s, text, line) do
    case :binary.split(text, [" ", "\t"], [:global, :trim_all]) do
      [epoch | numbers] when length(numbers) in [6, 9] ->
        ns = Enum.map(numbers, &Number.read(&1, line, "stateVector"))
        sample(s, epoch, ns, line)

      _ ->
        ParseError.fail(:invalid_row, line, "stateVector")
    end
  end

  def raw(%{mode: :cov, row: i} = s, text, line) when i < 6 do
    words = :binary.split(text, [" ", "\t"], [:global, :trim_all])

    unless length(words) == i + 1 and Map.has_key?(s.values, "EPOCH"),
      do: ParseError.fail(:invalid_row, line, "covarianceMatrix")

    keys = Enum.slice(Fields.covariance_keys(), div(i * (i + 1), 2), i + 1)

    values =
      Enum.zip_reduce(keys, words, s.values, fn key, word, acc ->
        Map.put(acc, key, Number.read(word, line, key))
      end)

    %{attach_comments(s) | row: i + 1, values: values}
  end

  def raw(_, _, line), do: ParseError.fail(:unexpected_block, line, "data row")

  def sample(s, epoch, numbers, line) do
    check_span(s, epoch, line)
    row = List.to_tuple([:binary.copy(epoch) | numbers])
    update_in(attach_comments(s).segment.samples, &[row | &1])
  end

  # Bound the live list copied by major collections while scanning large XML
  # binaries. Only our own validated row tuples enter these private batches.
  @batch_size 1024
  def xml_sample(s, epoch, ns, line) do
    s = sample(s, epoch, ns, line)

    if s.buffered + 1 == @batch_size do
      batch = :erlang.term_to_binary(s.segment.samples)
      %{s | batches: [batch | s.batches], buffered: 0, segment: %{s.segment | samples: []}}
    else
      %{s | buffered: s.buffered + 1}
    end
  end

  defp samples(s) do
    Enum.reduce(s.batches, Enum.reverse(s.segment.samples), fn batch, acc ->
      :lists.reverse(:erlang.binary_to_term(batch, [:safe]), acc)
    end)
  end

  defp close_group(%{group: nil} = s), do: s

  defp close_group(s) do
    s = save(s, s.group, s.values, Enum.reverse(s.comments))
    %{s | group: nil, values: %{}, units: %{}, comments: []}
  end

  defp save(s, :header, v, comments) do
    %{
      s
      | header:
          Orbital.Ccsds.Ndm.Fields.header(
            v,
            s.version,
            comments,
            s.line,
            s.profile == :gp_producer
          )
    }
  end

  defp save(s, :metadata, v, comments) do
    require_metadata(s, v, s.line)

    epochs =
      for {key, text} <- v,
          Fields.epoch?(key),
          into: %{},
          do: {key, check_epoch(text, v["TIME_SYSTEM"], s.line, key)}

    span =
      if s.type == :oem do
        start = epochs["START_TIME"]
        stop = epochs["STOP_TIME"]
        first = epochs["USEABLE_START_TIME"] || start
        last = epochs["USEABLE_STOP_TIME"] || stop

        unless start <= first and first <= last and last <= stop,
          do: ParseError.fail(:epoch_order, s.line, "USEABLE span")

        {start, stop}
      end

    if (s.type == :oem and s.scale) && s.scale != v["TIME_SYSTEM"],
      do: ParseError.fail(:time_system_mismatch, s.line, "TIME_SYSTEM")

    %{s | span: span, scale: v["TIME_SYSTEM"], segment: %{s.segment | metadata: v}}
    |> save_comments(:metadata, comments)
  end

  defp save(s, :samples, _, comments), do: save_comments(s, :samples, comments)
  defp save(s, :user, _, comments), do: save_comments(s, :user, comments)

  defp save(s, :covariance, v, comments) do
    keys = Fields.covariance_keys()
    require_fields(v, keys, s.line)

    if s.type == :oem do
      require_fields(v, ["EPOCH"], s.line)
      check_span(s, v["EPOCH"], s.line)

      case s.segment.covariances do
        [previous | _] ->
          if compare(v["EPOCH"], previous.epoch, s.scale) != :gt,
            do: ParseError.fail(:epoch_order, s.line, "covarianceMatrix")

        [] ->
          :ok
      end
    end

    cov = %Covariance{
      epoch: v["EPOCH"],
      cov_ref_frame: v["COV_REF_FRAME"],
      units: s.units,
      values: keys |> Enum.map(&Map.fetch!(v, &1)) |> List.to_tuple(),
      comments: comments
    }

    update_in(s.segment.covariances, &[cov | &1])
  end

  defp save(s, :maneuver, v, comments) do
    require_fields(v, Fields.keys(:opm, :maneuver), s.line)
    check_epoch(v["MAN_EPOCH_IGNITION"], s.scale, s.line, "MAN_EPOCH_IGNITION")
    update_in(s.segment.maneuvers, &[%{fields: v, comments: comments} | &1])
  end

  defp save(s, group, v, comments) do
    validate_block(s, group, v)
    put_in(s.segment.blocks[group], v) |> save_comments(group, comments)
  end

  defp require_metadata(%{profile: :gp_producer}, v, line) do
    for key <- ~w(OBJECT_NAME OBJECT_ID),
        not Map.has_key?(v, key),
        do: ParseError.fail(:missing_keyword, line, key)

    require_fields(v, ~w(CENTER_NAME REF_FRAME TIME_SYSTEM MEAN_ELEMENT_THEORY), line)
  end

  defp require_metadata(s, v, line),
    do: require_fields(v, @required_meta ++ required_meta(s.type), line)

  defp required_meta(:oem), do: ~w(START_TIME STOP_TIME)
  defp required_meta(:omm), do: ["MEAN_ELEMENT_THEORY"]
  defp required_meta(:opm), do: []

  defp validate_block(s, :state, v) do
    require_fields(v, Fields.keys(:opm, :state), s.line)
    check_epoch(v["EPOCH"], s.scale, s.line, "EPOCH")
  end

  defp validate_block(s, :mean, v) do
    require_fields(
      v,
      ~w(EPOCH ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER MEAN_ANOMALY),
      s.line
    )

    one_of(v, "SEMI_MAJOR_AXIS", "MEAN_MOTION", s.line)

    if s.segment.metadata["MEAN_ELEMENT_THEORY"] in ~w(SGP SGP4 SGP/SGP4 SGP4-XP),
      do: require_fields(v, ["MEAN_MOTION"], s.line)

    check_epoch(v["EPOCH"], s.scale, s.line, "EPOCH")
  end

  defp validate_block(s, :keplerian, v) do
    require_fields(
      v,
      ~w(SEMI_MAJOR_AXIS ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER GM),
      s.line
    )

    one_of(v, "TRUE_ANOMALY", "MEAN_ANOMALY", s.line)
  end

  defp validate_block(_, _, _), do: :ok

  defp one_of(v, a, b, line) do
    if Map.has_key?(v, a) == Map.has_key?(v, b),
      do: ParseError.fail(:invalid_combination, line, "#{a} / #{b}")
  end

  defdelegate require_fields(values, keys, line), to: Orbital.Ccsds.Ndm.Fields
  defdelegate check_epoch(text, scale, line, key), to: Orbital.Ccsds.Ndm.Fields

  defp check_span(%{span: {first, last}, scale: scale}, epoch, line) do
    point = check_epoch(epoch, scale, line, "EPOCH")

    unless first <= point and point <= last,
      do: ParseError.fail(:epoch_out_of_span, line, "EPOCH")
  end

  defp compare(a, b, scale) do
    ka = check_epoch(a, scale, nil, "EPOCH")
    kb = check_epoch(b, scale, nil, "EPOCH")

    cond do
      ka < kb -> :lt
      ka > kb -> :gt
      true -> :eq
    end
  end

  defp save_comments(s, _, []), do: s
  defp save_comments(s, section, comments), do: put_in(s.segment.comments[section], comments)

  def finish(s, line) do
    if s.mode in [:cov, :meta] or s.pending != [],
      do: ParseError.fail(:unexpected_block, line, s.group)

    s = s |> close_group() |> finish_segment(line)
    data = {s.type, s.header, Enum.reverse(s.segments)}
    if s.deviations == [], do: data, else: Tuple.insert_at(data, 3, Enum.reverse(s.deviations))
  end

  defp finish_segment(s, line) do
    validate_segment(s, line)
    seg = s.segment

    seg = %{
      seg
      | samples: samples(s),
        maneuvers: Enum.reverse(seg.maneuvers),
        covariances: Enum.reverse(seg.covariances),
        user_defined: Enum.reverse(seg.user_defined)
    }

    %{s | segments: [seg | s.segments], batches: [], buffered: 0}
  end

  defp validate_segment(s, line) do
    seg = s.segment
    if seg.metadata == %{}, do: ParseError.fail(:missing_keyword, line, "OBJECT_NAME")

    case s.type do
      :opm ->
        require_fields(seg.blocks, [:state], line)

        if seg.maneuvers != [] and is_nil(get_in(seg.blocks, [:spacecraft, "MASS"])),
          do: ParseError.fail(:invalid_combination, line, "MASS")

      :omm ->
        require_fields(seg.blocks, [:mean], line)
        validate_tle(seg, line)

      :oem ->
        if seg.samples == [] and s.batches == [],
          do: ParseError.fail(:missing_keyword, line, "stateVector")

        first = seg.metadata["USEABLE_START_TIME"] || seg.metadata["START_TIME"]

        case s.segments do
          [prev | _] ->
            stop = prev.metadata["USEABLE_STOP_TIME"] || prev.metadata["STOP_TIME"]

            if compare(first, stop, s.scale) == :lt,
              do: ParseError.fail(:epoch_order, line, "USEABLE_START_TIME")

          [] ->
            :ok
        end
    end

    :ok
  end

  # Writers accept constructed structs too. Reuse the block and cross-segment checks
  # directly so encoding never needs a second serialized copy of a large ephemeris.
  def validate_model(type, segments, header) do
    if segments == [] or (type != :oem and length(segments) != 1),
      do: ParseError.fail(:invalid_combination, nil, "segment")

    initial = new(type, header.version, nil)

    require_fields(
      Map.reject(
        %{"CREATION_DATE" => header.creation_date, "ORIGINATOR" => header.originator},
        fn {_, v} -> is_nil(v) end
      ),
      ~w(CREATION_DATE ORIGINATOR),
      nil
    )

    check_epoch(header.creation_date, "UTC", nil, "CREATION_DATE")

    Enum.reduce(segments, initial, fn seg, prev ->
      s = save(%{prev | segment: seg}, :metadata, seg.metadata, [])
      validate_segment(s, nil)

      for {group, v} <- seg.blocks do
        unless group in Fields.blocks(type) and
                 group in [:state, :mean, :keplerian, :spacecraft, :tle],
               do: ParseError.fail(:unexpected_block, nil, group)

        validate_block(s, group, v)
      end

      if type != :oem and seg.samples != [],
        do: ParseError.fail(:unexpected_block, nil, "stateVector")

      if type != :opm and seg.maneuvers != [],
        do: ParseError.fail(:unexpected_block, nil, "maneuverParameters")

      if type == :oem and seg.user_defined != [],
        do: ParseError.fail(:unexpected_block, nil, "USER_DEFINED")

      for {name, _} <- seg.user_defined, do: validate_user_name(name, nil)

      for sample <- seg.samples do
        unless is_tuple(sample) and tuple_size(sample) in [7, 10],
          do: ParseError.fail(:invalid_row, nil, "stateVector")

        check_span(s, elem(sample, 0), nil)
      end

      for m <- seg.maneuvers, do: save(s, :maneuver, m.fields, m.comments)

      if type != :oem and length(seg.covariances) > 1,
        do: ParseError.fail(:unexpected_block, nil, "covarianceMatrix")

      Enum.reduce(seg.covariances, nil, fn cov, prior ->
        unless is_tuple(cov.values) and tuple_size(cov.values) == 21,
          do: ParseError.fail(:invalid_row, nil, "covarianceMatrix")

        if type == :oem do
          check_span(s, cov.epoch, nil)

          if prior && compare(cov.epoch, prior, s.scale) != :gt,
            do: ParseError.fail(:epoch_order, nil, "covarianceMatrix")
        end

        cov.epoch
      end)

      %{s | segments: [seg]}
    end)

    :ok
  end

  defp validate_tle(seg, line) do
    tle = seg.blocks[:tle] || %{}

    {required, forbidden} =
      case seg.metadata["MEAN_ELEMENT_THEORY"] do
        "SGP4-XP" ->
          {~w(NORAD_CAT_ID BTERM AGOM), ~w(BSTAR MEAN_MOTION_DDOT)}

        # CCSDS 502.0-B-3 table 4-3 makes the derivatives conditional on SGP or PPT3.
        theory when theory in ~w(SGP4 SGP/SGP4) ->
          {~w(NORAD_CAT_ID BSTAR), ~w(BTERM AGOM)}

        "SGP" ->
          {~w(NORAD_CAT_ID MEAN_MOTION_DOT MEAN_MOTION_DDOT), ~w(BTERM AGOM)}

        "PPT3" ->
          {~w(MEAN_MOTION_DOT MEAN_MOTION_DDOT), []}

        _ ->
          {[], []}
      end

    require_fields(tle, required, line)

    if key = Enum.find(forbidden, &Map.has_key?(tle, &1)),
      do: ParseError.fail(:invalid_combination, line, key)
  end
end
