defmodule Orbital.Astro.Environment.Moon do
  @moduledoc """
  Geometric Earth-to-Moon positions and closed position balls in EME2000 km.
  Numeric epochs use the attached scene scale. Bounds cover the selected Chebyshev
  interpolant, not ephemeris error or apparent-place corrections.
  """
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime, Shadow}
  alias Orbital.Foundation.Vector3, as: V

  @enforce_keys [:source, :scale, :pieces]
  defstruct @enforce_keys

  @doc false
  def new!(%Ephemeris{target: 301, observer: 399, axes: :eci_j2000} = source, scale)
      when scale in [:utc, :tdb, :tai] do
    pieces =
      for {a, b, left, right, chain} <- source.pieces do
        grids =
          for {init, step, first, records} <- chain do
            bounds =
              for {mid, radius, p, _} <- Tuple.to_list(records) do
                {mid, radius, speed(p, radius)}
              end

            {init, step, first, List.to_tuple(bounds)}
          end

        {a, b, left, right, grids}
      end

    %__MODULE__{source: source, scale: scale, pieces: pieces}
  end

  def new!(_, _),
    do: raise(ArgumentError, "expected a prepared Earth-relative Moon ephemeris in EME2000")

  def describe(moon) do
    %{
      "model" => "geometric_moon_eme2000",
      "radius_km" => Shadow.moon_radius_km(),
      "time_scale" => Atom.to_string(moon.scale),
      "source" => moon.source.provenance
    }
  end

  def position_km(moon, t) do
    with tdb when is_number(tdb) <- EphemerisTime.tdb(t, moon.scale),
         {_, _, _} = p <- Ephemeris.position(moon.source, tdb),
         do: {:ok, p}
  end

  @doc "Returns {:ok, centre_km, reach_km} or :unknown across coverage, record or chain boundaries."
  def enclosure(%{scale: scale} = moon, a, b) when a <= b do
    with :ok <- EphemerisTime.continuous_span(scale, a, b),
         lo when is_number(lo) <- EphemerisTime.tdb(a, scale),
         hi when is_number(hi) and hi >= lo <- EphemerisTime.tdb(b, scale),
         {_, _, _, _, grids} <-
           Enum.find(moon.pieces, fn {x, y, left, right, _} ->
             (lo > x or (left and lo == x)) and (hi < y or (right and hi == y))
           end),
         {rate, error} <- Enum.reduce_while(grids, {0.0, 0.0}, &accumulate(&1, lo, hi, &2)) do
      mid = lo + (hi - lo) / 2
      centre = Ephemeris.position(moon.source, mid)
      {:ok, centre, rate * max(mid - lo, hi - mid) + error}
    else
      _ -> :unknown
    end
  end

  def enclosure(_, _, _), do: :unknown

  # Use exactly Segment.evaluate's record selection, including the closed
  # right endpoint. Adjacent records need not meet, even in a valid kernel.
  defp accumulate({init, step, first, rows}, lo, hi, {rate, error}) do
    i = min(floor((lo - init) / step) - first, tuple_size(rows) - 1)
    j = min(floor((hi - init) / step) - first, tuple_size(rows) - 1)
    {mid, radius, {speed, pad}} = elem(rows, i)

    if i == j and (lo - mid) / radius >= -1 and (hi - mid) / radius <= 1 do
      {:cont, {rate + speed, error + pad}}
    else
      {:halt, :unknown}
    end
  end

  # Prepared coordinates are stored highest degree first. Markov gives
  # |T'_k| <= k² on [-1,1]. Type 3 velocity coefficients are independent
  # and need not differentiate position. Allow for rounded arguments and
  # Clenshaw evaluation at both ends (intermediate U_k is bounded by k+1).
  defp speed(p, radius) do
    n = div(byte_size(p), 24)

    {_, sum, size} =
      for <<x::little-float, y::little-float, z::little-float <- p>>, reduce: {n - 1, 0.0, 0.0} do
        {k, s, v} ->
          norm = abs(x) + abs(y) + abs(z)
          {k - 1, s + k * k * norm, v + norm}
      end

    pad = 64 * 2.220446049250313e-16 * n * n
    {sum / radius * (1 + pad), size * pad}
  end

  @doc "Observer-relative unit direction and angular semi-diameter in radians."
  def disc(moon, t, observer) do
    with {:ok, p} <- position_km(moon, t) do
      relative = V.subtract(p, observer)
      r = V.norm(relative)
      radius = Shadow.moon_radius_km()

      if r > radius,
        do: {:ok, V.scale(relative, 1 / r), :math.asin(radius / r)},
        else: {:error, :spacecraft_inside_moon}
    end
  end
end
