defmodule Orbital.Astro.Environment.TimeEphemeris do
  @moduledoc """
  Geocentric TT−TDB in seconds and d(TT−TDB)/dTDB in seconds per second.

  Load a caller-supplied SPK with `Ephemeris.load/2`, then prepare an
  inclusive pair of TDB epochs. The returned model is self-contained.
  Pass it as `tdb_model:` to Epoch.convert or use numeric TDB seconds
  past J2000 for direct evaluation. There is no observer correction.

  Type 2 differentiates X. Type 3 uses the independent Vx series.
  Preparation checks the convention against Fairhead–Bretagnon at three
  points per selected span. Use `expect_sha256:` at load to pin the file.
  """
  @behaviour Orbital.Foundation.TDBModel
  alias Orbital.Astro.Environment.Ephemeris.{Chain, DAF, Segment}
  alias Orbital.Foundation.{Epoch, TimeScale}

  @center 1_000_000_000
  @targets [1_000_000_001, 1_000_000_003]
  @id "spk_time_ephemeris_tt_minus_tdb"
  @enforce_keys [:lo, :hi, :tdb, :tt, :pieces, :provenance]
  defstruct @enforce_keys

  @doc "Prepare only records intersecting the requested TDB window."
  def prepare(%DAF{} = kernel, {%Epoch{scale: :tdb} = a, %Epoch{scale: :tdb} = b} = window) do
    if Epoch.valid?(a) and Epoch.valid?(b) and Epoch.compare(a, b) != :gt do
      DAF.with_records(kernel, fn read ->
        lo = Epoch.to_seconds(a)
        hi = Epoch.to_seconds(b)
        directory = Enum.filter(kernel.segments, &(&1.target in @targets))
        if directory == [], do: missing(kernel, window)
        spans = Chain.partition(directory, lo, hi, &resolve/3)
        # A float can round an out-of-range split instant onto an endpoint.
        for e <- [a, b] do
          unless Enum.any?(directory, &inside?(e, {Epoch.new!(&1.lo), Epoch.new!(&1.hi)})),
            do: DAF.fail({:time_ephemeris_gap, e, e})
        end

        pieces =
          for {l, h, left, right, s} <- spans do
            grid = Segment.prepare_time(s, read, kernel.order, l, h)
            Enum.each(Enum.uniq([l, l + (h - l) / 2, h]), &check_convention(grid, &1))
            {l, h, left, right, grid}
          end

        source = evidence(kernel, window, spans, pieces)

        {:ok,
         %__MODULE__{
           lo: lo,
           hi: hi,
           pieces: pieces,
           tdb: window,
           tt: {mapped(a, pieces, lo), mapped(b, pieces, hi)},
           provenance: source
         }}
      end)
    else
      {:error, {:invalid_tdb_window, window}}
    end
  end

  def prepare(%DAF{}, window), do: {:error, {:invalid_tdb_window, window}}

  defp missing(kernel, window) do
    case Enum.find(kernel.segments, &(&1.target == 1_000_000_002)) do
      nil -> DAF.fail({:no_time_ephemeris_segment, window})
      s -> unsupported(:tcg_minus_tcb, s)
    end
  end

  # DAF stores summaries in descending priority. Never walk a body graph.
  defp resolve([], a, b), do: DAF.fail({:time_ephemeris_gap, a, b})

  defp resolve([s | _], _, _) do
    cond do
      s.center != @center -> unsupported(:center, s)
      s.frame != 1 -> unsupported(:frame, s)
      s.type in [102, 103, 120] -> unsupported(:tcb_argument, s)
      s.type not in [2, 3] -> unsupported(:type, s)
      true -> s
    end
  end

  defp unsupported(reason, s), do: DAF.fail({:unsupported_time_ephemeris, reason, s})

  defp check_convention(grid, t) do
    {value, rate} = Segment.time(grid, t, :rate)
    fb = fn x -> TimeScale.tt_minus_tdb(x, :fairhead_bretagnon) end
    check(t, :value, value, fb.(t), 50.0e-6)
    check(t, :rate, rate, (fb.(t + 100) - fb.(t - 100)) / 200, 1.0e-12)
  end

  defp check(t, quantity, x, y, limit) when abs(x - y) > limit do
    DAF.fail(
      {:time_ephemeris_convention, %{tdb_seconds: t, quantity: quantity, kernel: x, series: y}}
    )
  end

  defp check(_, _, _, _, _), do: :ok

  defp evidence(k, {a, b}, spans, pieces) do
    segments =
      for {_, _, _, _, s} <- spans,
          uniq: true,
          do: Map.new(s, fn {key, v} -> {Atom.to_string(key), v} end)

    window = [Epoch.to_map(a), Epoch.to_map(b)]

    %{
      "file_sha256" => k.sha256,
      "size_bytes" => k.size,
      "internal_file_name" => k.name,
      "dataset_label" => k.label,
      "segments" => segments,
      "window" => window,
      "convention" => "tt_minus_tdb",
      "argument" => "tdb",
      "units" => "s",
      "rate_units" => "s/s",
      "prepared_sha256" => Orbital.Artifact.CanonicalTerm.digest!({@id, k.sha256, window, pieces})
    }
  end

  @impl true
  def tdb_model_id(%__MODULE__{}), do: @id
  @impl true
  def tdb_source(p), do: p.provenance

  @doc "TT−TDB in seconds."
  def value(p, t), do: query(p, t, :value)
  @doc "Pair of TT−TDB and its rate with respect to TDB."
  def value_and_rate(p, t), do: query(p, t, :rate)
  @doc "One value and rate result per TDB second input, preserving errors in order."
  def batch(p, times), do: Enum.map(times, &value_and_rate(p, &1))

  defp query(p, t, kind) when is_number(t) and t >= p.lo and t <= p.hi,
    do: {:ok, Segment.time(Chain.select(p.pieces, t), t, kind)}

  defp query(_, t, _), do: outside(:tdb, t)

  defp outside(scale, t), do: {:error, {:outside_time_ephemeris_coverage, scale, t}}

  defp at(pieces, t), do: Segment.time(Chain.select(pieces, t), t, :value)
  defp mapped(e, pieces, t), do: %{Epoch.add(e, at(pieces, t)) | scale: :tt}
  defp inside?(e, {a, b}), do: Epoch.compare(e, a) != :lt and Epoch.compare(e, b) != :gt

  @impl true
  def offset(p, scale, t) when is_number(t), do: offset(p, scale, Epoch.new!(t, scale))

  def offset(p, :tdb, e) do
    if inside?(e, p.tdb), do: at(p.pieces, Epoch.to_seconds(e)), else: outside(:tdb, e)
  end

  def offset(p, :tt, e) do
    if inside?(e, p.tt) do
      # Solve t = TT - f(t). Clamp trial arguments only, never the result.
      seed = clamp(p, Epoch.to_seconds(e))
      trial = Epoch.add(e, -at(p.pieces, seed))
      dt = -at(p.pieces, clamp(p, Epoch.to_seconds(trial)))
      result = %{Epoch.add(e, dt) | scale: :tdb}
      if inside?(result, p.tdb), do: dt, else: outside(:tt, e)
    else
      outside(:tt, e)
    end
  end

  defp clamp(p, t), do: min(max(t, p.lo), p.hi)
end
