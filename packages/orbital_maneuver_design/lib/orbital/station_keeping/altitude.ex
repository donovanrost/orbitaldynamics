defmodule Orbital.ManeuverDesign.StationKeeping.Altitude do
  @moduledoc "Predictive drag makeup from a sliding one-revolution mean semimajor axis."
  @behaviour Orbital.ManeuverDesign.StationKeeping.Policy
  alias Orbital.ManeuverDesign.{Designs, Goal}
  alias Orbital.ManeuverDesign.StationKeeping.Arc

  @impl true
  def prepare(%{band_km: {lo, hi}} = opts, base)
      when is_number(lo) and is_number(hi) and hi > lo and lo > 0 do
    fraction = Map.get(opts, :target_fraction, 0.85)
    form = Map.get(opts, :burn_form, :pair)
    period = 2 * :math.pi() * :math.sqrt(:math.pow((hi + lo) / 2, 3) / base.mu)

    bounds = Map.get(opts, :radius_bounds_km)
    frozen = Map.get(opts, :target_e)

    bounds_ok =
      is_nil(bounds) or
        match?({a, b} when is_number(a) and is_number(b) and a >= 0 and b > a, bounds)

    frozen_ok =
      is_nil(frozen) or
        (form == :pair and
           match?({x, y} when is_number(x) and is_number(y) and x * x + y * y < 0.0004, frozen))

    if bounds_ok and frozen_ok and is_number(fraction) and fraction > 0 and fraction < 1 and
         form in [:single, :pair] do
      {:ok,
       %{
         lo: lo,
         target: lo + (hi - lo) * fraction,
         form: form,
         target_e: frozen,
         radial_bounds: Map.get(opts, :radius_bounds_km),
         period: period
       }}
    else
      {:error, :invalid_altitude_policy}
    end
  end

  def prepare(_, _), do: {:error, :invalid_altitude_policy}

  @impl true
  def quantities(p),
    do: [{"radius_km", &Orbital.Foundation.Vector3.norm(&1.position_km), p.radial_bounds}]

  @impl true
  def forecast(arc, p, c) do
    fun = &Arc.value(&1, :a, c.mu)
    crossing = Arc.first_crossing(arc, p.period, c.samples, fun, p.lo)
    mean = if arc.duration >= p.period, do: Arc.mean(arc, 0, p.period, c.samples, fun)

    if crossing do
      t = max(0, crossing + p.period / 2 - c.lead_s)

      values = %{
        "a_km" => mean,
        "predicted_crossing_epoch_s" => arc.origin + crossing + p.period / 2
      }

      values =
        if p.target_e do
          start = min(t, arc.duration - p.period)

          Map.merge(values, %{
            "mean_ex" => Arc.mean(arc, start, p.period, c.samples, &Arc.value(&1, :ex, c.mu)),
            "mean_ey" => Arc.mean(arc, start, p.period, c.samples, &Arc.value(&1, :ey, c.mu))
          })
        else
          values
        end

      {:burn, t, values}
    else
      {:coast, %{"a_km" => mean}}
    end
  end

  @impl true
  def design(base, p, c, id, values) do
    t =
      case Map.get(p, :target_e) do
        nil ->
          0.001

        {tx, ty} ->
          state = base.scenario.initial_state
          phase = :math.atan2(ty - values["mean_ey"], tx - values["mean_ex"])
          {:ok, l} = Goal.value(state, :longitude, base.mu)

          max(
            0.001,
            :math.fmod(phase - l + 4 * :math.pi(), :math.pi()) * p.period / (2 * :math.pi())
          )
      end

    last = if p.form == :pair, do: t + p.period / 2, else: t
    window = {last + 1, p.period, c.samples}
    duration = last + 1 + p.period
    base = %{base | scenario: %{base.scenario | duration_s: duration}}
    args = [engine: c.engine, id: id, target_e: Map.get(p, :target_e)]

    result =
      if p.form == :pair do
        Designs.maintenance_pair(base, t, p.period, window, p.target, args)
      else
        Designs.maintenance(base, t, window, p.target, args)
      end

    with {:ok, p} <- result, do: {:ok, p, duration, :drag}
  end
end
