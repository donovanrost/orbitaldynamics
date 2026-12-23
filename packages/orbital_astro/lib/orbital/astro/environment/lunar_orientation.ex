defmodule Orbital.Astro.Environment.LunarOrientation do
  @moduledoc """
  DE440 lunar libration and the independent IAU 2009 approximation.
  Prepare an inclusive epoch interval from the explicitly selected bundled
  kernel or a local binary PCK. Numeric evaluation uses TDB seconds from J2000.
  """
  alias Orbital.Astro.Environment.Ephemeris
  alias Ephemeris.DAF
  alias Orbital.Astro.EarthOrientation.Matrix, as: M
  alias Orbital.Foundation.Epoch

  defstruct [:lo, :hi, :grid, :sha256]
  @sha "341a65467c57c6e96024d478858b7a0348fe7786e0a0c4774e78363520f7600f"
  @deg :math.pi() / 180
  @arc @deg / 3600

  def prepare(source, span, opts \\ [])

  def prepare(:bundled, span, opts) do
    prepare(
      Application.app_dir(:orbital_astro, "priv/lunar/lunar-pa-2000-2050.bpc"),
      span,
      Keyword.put(opts, :expect_sha256, @sha)
    )
  end

  def prepare(source, {a, b}, opts) do
    with {:ok, k} <- DAF.load(source, opts, :pck),
         {:ok, start} <- Epoch.convert(a, :tdb, opts[:time_options] || []),
         {:ok, stop} <- Epoch.convert(b, :tdb, opts[:time_options] || []) do
      lo = Epoch.to_seconds(start)
      hi = Epoch.to_seconds(stop)
      # Type 2 PCK records have the same layout as type 2 SPK vectors.
      # Treat the base axes as the root to reuse interval selection, including
      # the common endpoint of the two full-kernel segments.
      if k.segments != [] and
           Enum.all?(k.segments, &match?(%{target: 31008, frame: 1, type: 2}, &1)) do
        segments = Enum.map(k.segments, &%{&1 | center: 1})

        with {:ok, grid} <- Ephemeris.prepare(%{k | segments: segments}, 31008, 1, {start, stop}) do
          {:ok, %__MODULE__{lo: lo, hi: hi, grid: grid, sha256: k.sha256}}
        end
      else
        {:error, :unsupported_lunar_kernel}
      end
    end
  end

  # The FK angles specify ME to PA. Transpose the product for PA to ME.
  @me M.transpose(
        M.multiply(M.rz(67.8526 * @arc), M.multiply(M.ry(78.6944 * @arc), M.rx(0.2785 * @arc)))
      )
  def pa_to_me, do: @me

  def rotation(%__MODULE__{lo: lo, hi: hi, grid: grid}, t) when t >= lo and t <= hi do
    {angles, rates} = Ephemeris.angles(grid, t)
    euler(angles, rates)
  end

  def rotation(%__MODULE__{}, _), do: {:error, :outside_lunar_coverage}
  def rotation(nil, _), do: {:error, {:missing_frame_data, :lunar_orientation}}

  # IAU 2009, as tabulated in pck00011. Phase and rate in degrees and
  # degrees/day, followed by pole RA, declination and meridian amplitudes.
  @terms [
    {125.045, -0.0529921, -3.8787, 1.5419, 3.5610},
    {250.089, -0.1059842, -0.1204, 0.0239, 0.1208},
    {260.008, 13.0120009, 0.0700, -0.0278, -0.0642},
    {176.625, 13.3407154, -0.0172, 0.0068, 0.0158},
    {357.529, 0.9856003, 0, 0, 0.0252},
    {311.589, 26.4057084, 0.0072, -0.0029, -0.0066},
    {134.963, 13.064993, 0, 0.0009, -0.0047},
    {276.617, 0.3287146, 0, 0, -0.0046},
    {34.226, 1.7484877, 0, 0, 0.0028},
    {15.134, -0.1589763, -0.0052, 0.0008, 0.0052},
    {119.743, 0.0036096, 0, 0, 0.0040},
    {239.961, 0.1643573, 0, 0, 0.0019},
    {25.053, 12.9590088, 0.0043, -0.0009, -0.0044}
  ]
  def iau(t) do
    d = t / 86400

    base =
      {269.9949 + 0.0031 * d / 36525, 66.5392 + 0.013 * d / 36525,
       38.3213 + d * (13.17635815 - 1.4e-12 * d), 0.0031 / 36525, 0.013 / 36525,
       13.17635815 - 2.8e-12 * d}

    {a, b, c, u, v, w} =
      Enum.reduce(@terms, base, fn {phase, rate, x, y, z}, {a, b, c, u, v, w} ->
        angle = (phase + rate * d) * @deg
        s = :math.sin(angle)
        k = :math.cos(angle)
        f = rate * @deg
        {a + x * s, b + y * k, c + z * s, u + x * k * f, v - y * s * f, w + z * k * f}
      end)

    factor = @deg / 86400
    euler({(a + 90) * @deg, (90 - b) * @deg, c * @deg}, {u * factor, -v * factor, w * factor})
  end

  defp euler({a, b, c}, {u, v, w}) do
    last = M.rz(c)
    pair = M.multiply(last, M.rx(b))
    {x, y, z} = M.rotate(pair, {0, 0, u})
    {dx, dy, _} = M.rotate(last, {v, 0, 0})
    {:ok, M.multiply(pair, M.rz(a)), {x + dx, y + dy, z + w}}
  end
end
