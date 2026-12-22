defmodule Orbital.Estimation.Station.Atmosphere do
  @moduledoc false
  import Orbital.Estimation.Station.Differential
  alias Orbital.Foundation.{Epoch}
  @rad :math.pi() / 180
  @year_rate 2 * :math.pi() / (365.25 * 86400)
  # Niell (1996), tables 1 and 2. Columns correspond to 15, 30, 45, 60, 75 degrees.
  @average [
    [0.0012769934, 0.0012683230, 0.0012465397, 0.0012196049, 0.0012045996],
    [0.0029153695, 0.0029152299, 0.0029288445, 0.0029022565, 0.0029024912],
    [0.062610505, 0.062837393, 0.063721774, 0.063824265, 0.064258455]
  ]
  @amplitude [
    [0, 0.000012709626, 0.000026523662, 0.000034000452, 0.000041202191],
    [0, 0.000021414979, 0.000030160779, 0.000072562722, 0.00011723375],
    [0, 0.000090128400, 0.000043497037, 0.00084795348, 0.0017037206]
  ]
  @wet [
    [0.00058021897, 0.00056794847, 0.00058118019, 0.00059727542, 0.00061641693],
    [0.0014275268, 0.0015138625, 0.0014572752, 0.0015007428, 0.0017599082],
    [0.043472961, 0.046729510, 0.043908931, 0.044626982, 0.054736038]
  ]
  @height [{0.0000253, 0}, {0.00549, 0}, {0.00114, 0}]
  def prepare(nil, _, _, _), do: {:ok, nil}

  def prepare(data, site, epoch, opts) when is_map(data) do
    with true <-
           Map.keys(data) -- [:dry_m, :wet_m, :pressure_hpa] == [] and
             not (Map.has_key?(data, :dry_m) and Map.has_key?(data, :pressure_hpa)),
         {:ok, utc} <- Epoch.convert(epoch, :utc, opts),
         {:ok, dry} <- hydrostatic(data, site, utc, opts),
         {:ok, wet} <- sample(Map.get(data, :wet_m, 0), utc, opts) do
      day = Integer.floor_div(utc.seconds + 43_200, 86_400)
      midnight = Epoch.new!(day * 86_400 - 43_200, :utc)
      date = Date.add(~D[2000-01-01], day)
      doy = Date.day_of_year(date) - 0.5 + Epoch.diff(utc, midnight) / 86_400
      phase = (doy - if(site.latitude_deg < 0, do: 211, else: 28)) * 86400 * @year_rate
      coord = min(4.0, max(0.0, abs(site.latitude_deg) / 15 - 1))

      interp = fn vals ->
        i = min(3, floor(coord))
        Enum.at(vals, i) + (coord - i) * (Enum.at(vals, i + 1) - Enum.at(vals, i))
      end

      hydro =
        Enum.zip_with(@average, @amplitude, fn a, b ->
          amp = interp.(b)
          {interp.(a) - amp * :math.cos(phase), amp * :math.sin(phase) * @year_rate}
        end)

      {:ok,
       %{
         hydro: hydro,
         wet: Enum.map(@wet, &{interp.(&1), 0}),
         height: max(0, site.altitude_km),
         dry_delay: dry,
         wet_delay: wet
       }}
    else
      false -> {:error, :invalid_atmosphere}
      err -> err
    end
  end

  def prepare(_, _, _, _), do: {:error, :invalid_atmosphere}

  defp hydrostatic(%{pressure_hpa: p}, s, t, opts) do
    k = 0.0022768 / (1 - 0.00266 * :math.cos(2 * s.latitude_deg * @rad) - 0.00028 * s.altitude_km)
    with {:ok, {v, r}} <- sample(p, t, opts), do: {:ok, {k * v, k * r}}
  end

  defp hydrostatic(d, _, t, opts), do: sample(Map.get(d, :dry_m, 0), t, opts)
  defp sample(x, _, _) when is_number(x) and x >= 0, do: {:ok, {x, 0}}

  defp sample(series, t, opts) when is_list(series) do
    with {:ok, table} <- series(series, opts), do: sample(table, t, opts)
  end

  defp sample({:utc_series, points}, t, _) when is_tuple(points) and tuple_size(points) > 0 do
    last = tuple_size(points) - 1
    {a, v} = elem(points, 0)
    {b, _} = elem(points, last)

    cond do
      Epoch.compare(t, a) == :lt or Epoch.compare(t, b) == :gt ->
        {:error, :no_troposphere_coverage}

      last == 0 ->
        {:ok, {v, 0}}

      true ->
        i = bracket(points, t, 0, last)
        {lo, x} = elem(points, i)
        {hi, y} = elem(points, i + 1)
        slope = (y - x) / Epoch.diff(hi, lo)
        {:ok, {x + Epoch.diff(t, lo) * slope, slope}}
    end
  end

  defp sample(_, _, _), do: {:error, :invalid_atmosphere}

  def series(input, opts) do
    with {:ok, [_ | _] = points} <-
           Enum.reduce_while(input, {:ok, []}, fn
             {%Epoch{} = epoch, v}, {:ok, acc} when is_number(v) and v >= 0 ->
               with {:ok, e} <- Epoch.convert(epoch, :utc, opts),
                    true <- acc == [] or Epoch.compare(elem(hd(acc), 0), e) == :lt do
                 {:cont, {:ok, [{e, v} | acc]}}
               else
                 _ -> {:halt, {:error, :invalid_atmosphere_series}}
               end

             _, _ ->
               {:halt, {:error, :invalid_atmosphere_series}}
           end) do
      {:ok, {:utc_series, points |> Enum.reverse() |> List.to_tuple()}}
    else
      {:ok, []} -> {:error, :invalid_atmosphere_series}
      err -> err
    end
  end

  defp bracket(_, _, lo, hi) when hi - lo == 1, do: lo

  defp bracket(points, sec, lo, hi) do
    mid = div(lo + hi, 2)

    if Epoch.compare(elem(elem(points, mid), 0), sec) != :gt,
      do: bracket(points, sec, mid, hi),
      else: bracket(points, sec, lo, mid)
  end

  # Value/time-derivative pairs; each member may also carry Cartesian partials.
  defp sum({a, b}, {c, d}), do: {add(a, c), add(b, d)}
  defp product({a, b}, {c, d}), do: {mul(a, c), add(mul(a, d), mul(b, c))}

  defp ratio({a, b}, {c, d}) do
    y = divide(a, c)
    {y, divide(sub(b, mul(y, d)), c)}
  end

  defp fraction(x, [a, b, c]), do: sum(x, ratio(a, sum(x, ratio(b, sum(x, c)))))
  defp mapping(x, coeff), do: ratio(fraction({1, 0}, coeff), fraction(x, coeff))

  # Range and integrated Doppler need only mapping values and their state partials.
  def slant(a, sine) do
    map = fn [{aa, _}, {b, _}, {c, _}] ->
      top = 1 + aa / (1 + b / (1 + c))
      divide(top, add(sine, divide(aa, add(sine, divide(b, add(sine, c))))))
    end

    height = mul(a.height, sub(divide(1, sine), map.(@height)))

    mul(
      0.001,
      add(
        mul(elem(a.dry_delay, 0), add(map.(a.hydro), height)),
        mul(elem(a.wet_delay, 0), map.(a.wet))
      )
    )
  end

  def delay(a, sine, sine_rate) do
    x = {sine, sine_rate}
    dry = mapping(x, a.hydro)
    height = product({a.height, 0}, sum(ratio({1, 0}, x), product({-1, 0}, mapping(x, @height))))

    sum(product(sum(dry, height), a.dry_delay), product(mapping(x, a.wet), a.wet_delay))
    |> product({0.001, 0})
  end

  def apparent(e, h) do
    deg = divide(e, @rad)
    base = add(1.728, mul(deg, add(0.5411, mul(0.03723, deg))))
    lin = add(0.1815, mul(deg, add(0.06272, mul(0.01380, deg))))
    quad = add(0.01727, mul(0.008288, deg))
    add(e, divide(@rad, add(base, mul(h, add(lin, mul(h, quad))))))
  end
end
