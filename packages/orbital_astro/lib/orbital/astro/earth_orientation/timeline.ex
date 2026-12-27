defmodule Orbital.Astro.EarthOrientation.Timeline do
  @moduledoc """
  Earth-orientation source paired with a CIP table for a closed query span.
  Times outside the prepared span are rejected. Nominal orientation uses zero
  DUT1, polar motion, celestial pole offsets and excess length of day.
  """
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Parameters, Series, CIPTable, Subdaily}
  alias Orbital.Foundation.{Epoch, Frame}
  @enforce_keys [:source, :cip, :predicted]
  defstruct @enforce_keys ++
              [packed: nil, corrections: nil, span_evidence: nil, leap_seconds: nil]

  {:ok, zero} =
    Parameters.new(%{
      ut1_utc_s: 0.0,
      xp_arcsec: 0.0,
      yp_arcsec: 0.0,
      dx_mas: 0.0,
      dy_mas: 0.0,
      lod_s: 0.0
    })

  @zero zero

  def describe(%__MODULE__{source: %Series{} = source} = timeline),
    do:
      describe(source)
      |> Map.merge(timeline.span_evidence || %{})
      |> Map.put(:predicted, timeline.predicted)

  def describe(%__MODULE__{source: source}), do: describe(source)

  def describe(:nominal), do: %{"quality" => "nominal"}

  def describe(%Series{provenance: p}) do
    %{
      subdaily: p.subdaily,
      format: p.format,
      column_set: p.column_set,
      sha256: p.sha256,
      retrieved_on: p.retrieved_on && Date.to_iso8601(p.retrieved_on),
      coverage_mjd: p.coverage_mjd,
      interpolation: p.interpolation,
      derivations: p.derivations,
      forecast_start_mjd: p.forecast_start_mjd,
      leap_table_sha256: p.leap_table.sha256,
      beyond_leap_table_expiry: p.beyond_leap_table_expiry
    }
  end

  def describe(%Parameters{} = p),
    do: %{fixed: p.supplied, rates: Parameters.rates(p), subdaily: Subdaily.describe(p.subdaily)}

  def for_states(source, states, opts \\ [])
  def for_states(%__MODULE__{} = timeline, _, _), do: {:ok, timeline}
  def for_states(:synthetic, _, _), do: {:ok, :synthetic}

  def for_states(source, [first | _] = states, opts),
    do: prepare(source, first.epoch, List.last(states).epoch, opts)

  def for_states(_, _, _), do: {:error, :empty_orientation_span}

  defp nominal_parameters(nil), do: @zero
  defp nominal_parameters(h), do: %{@zero | leap_seconds: h}

  @doc "Nominal zero EOP with exact CIP evaluation at each epoch."
  def nominal, do: %__MODULE__{source: :nominal, cip: :exact, predicted: :allow}

  def prepare(source, first, last, opts \\ []) do
    with {:ok, timeline} <- preflight(source, first, last, opts),
         do: prepare_table(timeline, first, last)
  end

  @doc "Validate the span and describe its EOP support without evaluating the CIP series."
  def preflight(source, first, last, opts) do
    predicted = Keyword.get(opts, :predicted, :allow)

    with true <- predicted in [:allow, :reject],
         :ok <- freshness(source, opts),
         {:ok, evidence} <- span_evidence(source, first, last) do
      evidence =
        if evidence && is_struct(opts[:as_of], Date),
          do:
            Map.merge(evidence, %{
              as_of: Date.to_iso8601(opts[:as_of]),
              max_age_days: opts[:max_age_days]
            }),
          else: evidence

      {:ok,
       %__MODULE__{
         source: source,
         cip: :exact,
         predicted: predicted,
         span_evidence: evidence,
         leap_seconds: if(source == :nominal, do: opts[:leap_seconds])
       }}
    else
      false -> {:error, :invalid_prediction_policy}
      error -> error
    end
  end

  @doc "Build the four-hour CIP table for a preflighted span."
  def prepare_table(%__MODULE__{source: source} = timeline, first, last) do
    source = time_source(source, timeline.leap_seconds)

    with {:ok, a} <- tt(source, first),
         {:ok, b} <- tt(source, last),
         {:ok, cip} <- CIPTable.build(Epoch.to_seconds(a), Epoch.to_seconds(b)) do
      corrections =
        case source do
          %Series{subdaily: components} ->
            Subdaily.prepare(components, cip.first_tt_s, cip.last_tt_s, 1800)

          _ ->
            nil
        end

      packed = pack(cip, corrections, source)
      {:ok, %{timeline | cip: cip, corrections: corrections, packed: packed}}
    end
  end

  defp pack(cip, corrections, source) do
    bias = EarthOrientation.Matrix.transpose(EarthOrientation.Model.bias())

    header =
      floats([
        cip.first_tt_s,
        cip.last_tt_s,
        cip.step_s | Tuple.to_list(bias) |> Enum.flat_map(&Tuple.to_list/1)
      ])

    header =
      case corrections do
        nil ->
          header

        {first, h, samples} ->
          <<header::binary, first::float-native, h::float-native, knots(samples)::binary>>
      end

    {days, fixed} =
      case source do
        %Series{} ->
          {source.packed_days, <<>>}

        %Parameters{} = p ->
          {<<>>, floats([p.supplied.ut1_utc_s, p.xp_rad, p.yp_rad, p.dx_rad, p.dy_rad])}
      end

    leaps = source.leap_seconds || Orbital.Foundation.LeapSeconds.table()

    offsets =
      for {utc, tai, d} <- leaps.entries,
          into: <<>>,
          do: <<utc::signed-native-64, tai::signed-native-64, d::signed-native-64>>

    {header, knots(cip.samples), days, fixed, offsets}
  end

  defp floats(xs), do: for(x <- xs, into: <<>>, do: <<x::float-native>>)

  defp knots(samples),
    do: for(xyz <- Tuple.to_list(samples), into: <<>>, do: floats(Tuple.to_list(xyz)))

  @doc "Prepare one orientation spanning endpoints expressed in different time scales."
  def prepare_epochs(source, epochs, opts) do
    clock = time_source(source, opts[:leap_seconds])

    bounds =
      Enum.reduce_while(epochs, nil, fn epoch, bounds ->
        case tt(clock, epoch) do
          {:ok, time} ->
            seconds = Epoch.to_seconds(time)
            {first, last} = bounds || {seconds, seconds}
            {:cont, {min(first, seconds), max(last, seconds)}}

          error ->
            {:halt, error}
        end
      end)

    case bounds do
      {first, last} when is_number(first) ->
        prepare(source, Epoch.new!(first, :tt), Epoch.new!(last, :tt), opts)

      nil ->
        {:error, :empty_orientation_span}

      error ->
        error
    end
  end

  defp span_evidence(%Series{} = series, first, last), do: Series.span(series, first, last)
  defp span_evidence(_, _, _), do: {:ok, nil}

  defp freshness(source, opts) do
    case Keyword.fetch(opts, :max_age_days) do
      :error -> :ok
      {:ok, limit} -> Series.check_age(source, Keyword.get(opts, :as_of), limit)
    end
  end

  defp time_source(:nominal, h), do: nominal_parameters(h)
  defp time_source(source, _), do: source

  defp tt(%Series{} = s, %Epoch{scale: :ut1} = epoch) do
    with {:ok, tai} <- Series.to_tai(s, epoch), do: Epoch.convert(tai, :tt)
  end

  defp tt(%Series{} = s, epoch),
    do: Epoch.convert(epoch, :tt, Orbital.Foundation.LeapSeconds.options(s.leap_seconds))

  defp tt(%Parameters{} = p, epoch), do: Epoch.convert(epoch, :tt, Parameters.time_options(p))
  defp tt(_, _), do: {:error, :invalid_orientation_source}

  def parameters(%__MODULE__{source: :nominal, leap_seconds: h}, _),
    do: {:ok, nominal_parameters(h), %{quality: :nominal}}

  def parameters(%__MODULE__{source: %Parameters{} = p}, _), do: {:ok, p, %{quality: :fixed}}

  def parameters(
        %__MODULE__{source: %Series{} = s, predicted: policy, corrections: table},
        epoch
      ),
      do: Series.lookup(s, epoch, policy, :sample, table)

  @doc false
  def rotation_parameters(
        %__MODULE__{source: %Series{} = s, predicted: policy, corrections: table},
        epoch,
        mode
      ),
      do: Series.lookup(s, epoch, policy, mode, table)

  def rotation_parameters(%__MODULE__{source: :nominal, leap_seconds: h}, _, _),
    do: {:ok, nominal_parameters(h)}

  def rotation_parameters(%__MODULE__{source: %Parameters{} = p}, _, _), do: {:ok, p}

  def rotation_at(timeline, epoch, frame), do: rotation(timeline, epoch, frame, :state)
  @doc "Position-only orientation. No angular velocity is computed."
  def position_at(timeline, epoch, frame), do: rotation(timeline, epoch, frame, :position)

  @doc false
  def tide_at(%__MODULE__{source: %Series{}} = timeline, %Epoch{scale: :tdb} = epoch) do
    with {:ok, tt} <- Epoch.convert(epoch, :tt), do: tide_at(timeline, tt)
  end

  def tide_at(timeline, epoch) do
    with {:ok, p} <- rotation_parameters(timeline, epoch, :position),
         {:ok, r} <- EarthOrientation.position_rotation(epoch, p, timeline.cip) do
      {:ok, EarthOrientation.from_eme2000(r), p.xp_rad, p.yp_rad}
    end
  end

  # EOP lookup, celestial motion and ERA all use the same TDB → TT conversion.
  defp rotation(
         %__MODULE__{source: %Series{}} = timeline,
         %Epoch{scale: :tdb} = epoch,
         frame,
         mode
       ) do
    with {:ok, tt} <- Epoch.convert(epoch, :tt), do: rotation(timeline, tt, frame, mode)
  end

  defp rotation(%__MODULE__{} = timeline, epoch, frame, mode) do
    with {:ok, p} <- rotation_parameters(timeline, epoch, mode),
         {:ok, r} <- EarthOrientation.rotation(epoch, p, timeline.cip, mode) do
      cond do
        frame == Frame.earth_inertial_j2000() -> {:ok, EarthOrientation.from_eme2000(r)}
        frame == Frame.gcrf() -> {:ok, r}
        true -> {:error, :unsupported_celestial_frame}
      end
    end
  end
end
