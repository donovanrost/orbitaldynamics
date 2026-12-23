defmodule Orbital.Lifetime.Reentry.Fit do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.Lifetime.{Decay, Orbit, Weather}
  alias Orbital.Astro.Environment.NRLMSISE00.Native

  def run(history, opts) do
    opts = Keyword.validate!(opts, [:backend, :forecast, :weather, :bounds, :noise_km])

    unless is_list(history) and length(history) >= 3,
      do: raise(ArgumentError, "need at least three states")

    rows =
      Enum.map(history, fn {t, o} ->
        t = Arguments.number!(t, "epoch_s", 536_500_800, 3_155_716_700)
        s = Orbit.initial(o, Epoch.new!(t, :utc))

        unless Orbit.perigee(s) > 120 and Orbit.apogee(s) <= 2000.000001,
          do: raise(ArgumentError, "fit requires LEO above 120 km")

        {t, s}
      end)

    {t, start} = hd(rows)
    {last, stop} = List.last(rows)
    noise = Arguments.number!(Keyword.get(opts, :noise_km, 0), "noise_km", 0, 2000)

    unless start.a - stop.a > :math.sqrt(2) * noise,
      do: raise(ArgumentError, "insufficient net decay")

    {lo, hi} =
      case Keyword.get(opts, :bounds, {1.0e-6, 0.25}) do
        {_, _} = bounds -> bounds
        _ -> raise ArgumentError, "expected {lower, upper} bounds"
      end

    unless is_number(lo) and is_number(hi) and lo >= 1.0e-10 and lo < hi and hi <= 0.25,
      do: raise(ArgumentError, "invalid fit bounds")

    backend = Keyword.get(opts, :backend, if(Native.available?(), do: :native, else: :elixir))
    c = %{epoch: t, limit: last - t, backend: backend, step: 1, resolution: 1, floor: 120}
    w = Weather.sources(%{}, opts, c)["nominal"] || raise ArgumentError, "need nominal weather"

    arcs =
      Enum.map(Enum.chunk_every(rows, 2, 1, :discard), fn [{a, s}, {b, z}] ->
        if b <= a, do: raise(ArgumentError, "epochs must increase")
        {Decay.prepare(%{c | epoch: a, limit: b - a}, w), s, z.a}
      end)

    {b, errors} = search(arcs, :math.log(lo), :math.log(hi))
    if is_nil(errors), do: raise(ArgumentError, "decay exceeds fit span")
    n = length(errors)
    mean = Enum.sum(errors) / n

    %{
      "effective_cd_area_mass_m2_kg" => b,
      "residuals_km" => errors,
      "scatter_km" =>
        :math.sqrt(Enum.sum_by(errors, fn x -> (x - mean) * (x - mean) end) / (n - 1)),
      "at_bound" => b <= lo * 1.00001 or b >= hi * 0.99999,
      "weather" => Weather.json(w.identity)
    }
  end

  # Golden-section search in log space. Reuse one complete history
  # evaluation at every contraction of the interval.
  @ratio (:math.sqrt(5) - 1) / 2
  defp search(arcs, lo, hi) do
    x = hi - @ratio * (hi - lo)
    y = lo + @ratio * (hi - lo)
    refine(arcs, lo, hi, {x, cost(arcs, x)}, {y, cost(arcs, y)})
  end

  defp refine(arcs, lo, hi, _, _) when hi - lo < 1.0e-6 do
    b = :math.exp((lo + hi) / 2)
    {b, residuals(arcs, b)}
  end

  defp refine(arcs, lo, hi, {x, fx} = left, {y, fy} = right) do
    # A trial falling below the averaging floor is infeasible.
    if fy == :invalid or (fx != :invalid and fx <= fy) do
      z = y - @ratio * (y - lo)
      refine(arcs, lo, y, {z, cost(arcs, z)}, left)
    else
      z = x + @ratio * (hi - x)
      refine(arcs, x, hi, right, {z, cost(arcs, z)})
    end
  end

  defp cost(arcs, x) do
    case residuals(arcs, :math.exp(x)) do
      nil -> :invalid
      errors -> Enum.sum_by(errors, &(&1 * &1))
    end
  end

  defp residuals(arcs, b) do
    Enum.reduce_while(arcs, [], fn {c, s, target}, acc ->
      r = Decay.run(c, s, b, false)
      if r.hit, do: {:halt, nil}, else: {:cont, [r.state.a - target | acc]}
    end)
    |> case do
      nil -> nil
      values -> Enum.reverse(values)
    end
  end
end
