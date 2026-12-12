defmodule Orbital.ManeuverDesign.StationKeeping.GroundTrack do
  @moduledoc """
  Controls the longitude of successive ascending nodes for a supplied repeat orbit.
  The reference epoch and longitude identify one ascending node. The nodal period
  and integer revolution/day counts define the reference progression.
  """
  @behaviour Orbital.ManeuverDesign.StationKeeping.Policy
  alias Orbital.ManeuverDesign.StationKeeping.{Arc, Altitude}
  alias Orbital.Foundation.Epoch

  @impl true
  def prepare(
        %{
          reference_epoch: %Epoch{} = e,
          reference_longitude_rad: lon,
          nodal_period_s: period,
          revolutions: revs,
          days: days,
          half_width_rad: width,
          body_frame: frame
        } = opts,
        b
      )
      when is_integer(revs) and revs > 0 and is_integer(days) and days > 0 and is_number(width) and
             width > 0 and is_number(period) and period > 0 and is_number(lon) do
    with true <-
           e.scale == b.scenario.initial_state.epoch.scale and
             Map.get(opts, :burn_form, :pair) in [:single, :pair],
         {:ok, frame, _} <- Arc.prepare_frame(frame, b) do
      {:ok,
       %{
         epoch: e.seconds_since_j2000,
         longitude: lon,
         period: period,
         node_step: -2 * :math.pi() * days / revs,
         width: width,
         frame: frame,
         form: Map.get(opts, :burn_form, :pair)
       }}
    else
      false -> {:error, :invalid_ground_track}
      error -> error
    end
  end

  def prepare(_, _), do: {:error, :invalid_ground_track}

  @impl true
  def quantities(_), do: []

  @impl true
  def forecast(arc, p, c) do
    nodes = nodes(arc, arc.duration, p)

    values = %{
      "forecast_ascending_nodes" => Enum.map(nodes, fn {t, x} -> [arc.origin + t, x] end)
    }

    bracket =
      nodes
      |> Enum.chunk_every(3, 1, :discard)
      |> Enum.find(fn [{_, a}, {_, b}, {_, d}] ->
        abs(d) >= p.width and (d - b) * d > 0 and (b - a) * d >= 0
      end)

    if bracket do
      [{t0, x0}, {t1, x1}, {t2, x2}] = bracket
      v0 = (x1 - x0) / (t1 - t0)
      v1 = (x2 - x1) / (t2 - t1)
      accel = 2 * (v1 - v0) / (t2 - t0)
      t = max(0, t2 - c.lead_s)
      drift = v1 + accel * (t - (t2 + t1) / 2)
      x = x1 + v1 * (t - t1) + accel * (t - t1) * (t - t2) / 2
      goal = if accel >= 0, do: -0.85 * p.width, else: 0.85 * p.width
      wanted = if(accel >= 0, do: -1, else: 1) * :math.sqrt(max(0, 2 * accel * (x - goal)))
      start = min(t, max(0, arc.duration - p.period))
      a = Arc.mean(arc, start, p.period, c.samples, &Arc.value(&1, :a, c.mu))
      da = (drift - wanted) * 2 * a / (3 * abs(p.node_step / p.period))
      {:burn, t, Map.put(values, "target_a_km", a + da)}
    else
      {:coast, values}
    end
  end

  def events(arc, duration, p) do
    Enum.map(nodes(arc, duration, p), fn {t, x} ->
      %{"epoch_s" => arc.origin + t, "node_error_rad" => x, "outside_band" => abs(x) > p.width}
    end)
  end

  defp nodes(arc, duration, p) do
    z = fn t -> elem(Arc.state(arc, t).position_km, 2) end

    Arc.grid(duration, p.period / 4)
    |> Enum.map(&{&1, z.(&1)})
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.flat_map(fn [{_, a} = left, {_, b} = right] ->
      if a <= 0 and b > 0 do
        t = Arc.root(z, left, right)
        {lon, _} = Arc.geographic(Arc.state(arc, t), p.frame)
        k = round((arc.origin + t - p.epoch) / p.period)
        [{t, Arc.wrap(lon - p.longitude - k * p.node_step)}]
      else
        []
      end
    end)
  end

  @impl true
  def design(b, p, c, id, values) do
    with {:ok, problem, duration, _} <-
           Altitude.design(
             b,
             %{form: p.form, period: p.period, target: values["target_a_km"]},
             c,
             id,
             values
           ),
         do: {:ok, problem, duration, :ground_track}
  end
end
