defmodule Orbital.Coverage do
  @moduledoc """
  Geometric coverage over WGS 84 cell centres. Build the coverage NIF first.
  See the package guide for input maps, units, censoring and sampling limits.
  """
  alias Orbital.Coverage.{Grid, Source, Native, Report}
  alias Orbital.Foundation.{Arguments, Ellipsoid}
  alias Orbital.Artifact.Encoding

  @defaults [
    epoch_s: nil,
    duration_s: nil,
    sensor: nil,
    grid: nil,
    size: nil,
    step_s: 10,
    output_step_s: 60,
    band_width_deg: 10,
    workers: 4,
    cells: true,
    intervals: false,
    tolerance_s: 0.001
  ]
  @doc "Return a deterministic grid_coverage.v1 report. Epoch is UTC seconds from J2000."
  def run!(design, opts), do: elem(profile!(design, opts), 0)

  @doc false
  def profile!(design, opts, mode \\ :indexed) do
    start = System.monotonic_time(:microsecond)
    o = Keyword.validate!(opts, @defaults) |> Map.new()

    unless is_integer(o.workers) and o.workers in 1..64 and is_integer(o.band_width_deg) and
             o.band_width_deg in 1..180 and is_boolean(o.cells) and is_boolean(o.intervals),
           do: raise(ArgumentError, "invalid worker, band or output options")

    Arguments.number!(o.epoch_s, "epoch_s", -1.58e9, 3.16e9)
    duration = Arguments.number!(o.duration_s, "duration_s", 0.01, 2_678_400)
    step = Arguments.number!(o.step_s, "step_s", 0.01, 3600)
    output = Arguments.number!(o.output_step_s, "output_step_s", 0.1, 2_678_400)
    tol = Arguments.number!(o.tolerance_s, "tolerance_s", 1.0e-6, step)
    bands = ceil(180 / o.band_width_deg)

    if duration / output > 1.0e6 or duration / output * bands > 2.0e6,
      do: raise(ArgumentError, "too many output samples")

    sensor = sensor!(o.sensor)
    {rows, grid} = Grid.build!(o.grid)
    points = grid["scheme"] == "points"
    frames = Source.frames(o.epoch_s, duration)
    {fleet, size, digest, evidence} = Source.fleet(design, o)
    inputs = Map.drop(o, [:workers]) |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)

    inputs =
      Map.merge(Map.merge(inputs, evidence), %{
        "grid" => Map.merge(o.grid, grid) |> Map.put("count", length(rows)),
        "design" => design,
        "design_sha256" => Encoding.content_digest(design),
        "member_state_sha256" => digest,
        "size" => size,
        "orientation" => "IAU 2006/2000A nominal EOP",
        "sun" => %Orbital.Astro.Environment.AnalyticSun{}.identity,
        "kernel" => "j2_hermite_10s.v1"
      })

    inputs =
      if mode == :sampled, do: Map.put(inputs, "kernel", "sample_midpoints.v1"), else: inputs

    Native.load!()

    controls =
      {duration, step, if(mode == :sampled, do: step, else: tol), output, bands, o.intervals,
       mode != :brute}

    # Count equal-area cells as integers. Keep nonuniform weights in one
    # partition so their floating-point sums never depend on worker count.
    chunks =
      Enum.chunk_every(rows, if(points, do: length(rows), else: ceil(length(rows) / o.workers)))

    ready = System.monotonic_time(:microsecond)

    results =
      Task.async_stream(
        chunks,
        fn chunk ->
          data =
            for {lat, lon, w} <- chunk, into: <<>> do
              {up, p} = Ellipsoid.site(Ellipsoid.wgs84(), lat, lon, 0)

              Source.pack(
                [lon] ++
                  Tuple.to_list(p) ++
                  Tuple.to_list(up) ++ [if(points, do: w, else: 1), Report.band(lat, o)]
              )
            end

          Native.scan(fleet, frames, data, sensor, controls)
        end,
        timeout: :infinity,
        max_concurrency: o.workers
      )
      |> Enum.map(fn {:ok, r} -> r end)

    scanned = System.monotonic_time(:microsecond)
    report = Report.build(inputs, rows, results, o, points)
    reduced = System.monotonic_time(:microsecond)
    hash = Encoding.content_digest(report)
    done = System.monotonic_time(:microsecond)
    counts = Enum.map(results, fn {_, _, c} -> Tuple.to_list(c) end) |> Enum.zip_with(&Enum.sum/1)

    {Map.put(report, "sha256", hash),
     %{
       prepare_us: ready - start,
       scan_us: scanned - ready,
       reduce_us: reduced - scanned,
       hash_us: done - reduced,
       counts: counts
     }}
  end

  defp sensor!(s) when is_map(s) do
    common = ~w(min_elevation_deg max_range_km min_sun_deg max_sun_deg)

    {cone, x, y, keys} =
      case s do
        %{"half_angle_deg" => a} ->
          {a, 90, 90, ~w(half_angle_deg)}

        %{"along_deg" => x, "across_deg" => y} ->
          {Map.get(s, "max_off_nadir_deg", 90),
           Arguments.number!(x, "along_deg", 1.0e-6, 89.999999),
           Arguments.number!(y, "across_deg", 1.0e-6, 89.999999),
           ~w(along_deg across_deg max_off_nadir_deg)}

        _ ->
          raise ArgumentError, "expected cone or rectangle"
      end

    unless Map.keys(s) -- (keys ++ common) == [], do: raise(ArgumentError, "unknown sensor field")
    lo = Arguments.number!(Map.get(s, "min_sun_deg", -90), "min_sun_deg", -90, 90)
    hi = Arguments.number!(Map.get(s, "max_sun_deg", 90), "max_sun_deg", lo, 90)

    Source.pack([
      Arguments.number!(cone, "cone", 1.0e-6, 90),
      x,
      y,
      Arguments.number!(Map.get(s, "min_elevation_deg", 0), "elevation", 0, 90),
      Arguments.positive!(Map.get(s, "max_range_km", 1.0e15), "range"),
      lo,
      hi
    ])
  end

  defp sensor!(_), do: raise(ArgumentError, "expected sensor map")
end
