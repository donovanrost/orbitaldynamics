defmodule Orbital.Lifetime.Reentry.Flight do
  @moduledoc false
  alias Orbital.Lifetime.{Decay, Orbit, Reentry.Terminal}
  alias Orbital.Foundation.{Arguments, Epoch, StateVector, Frame}
  @rad :math.pi() / 180

  def initial(orbit, t) do
    epoch = Epoch.new!(t, :utc)

    {s, state, closure} =
      case orbit do
        %{"position_km" => r, "velocity_km_s" => v}
        when map_size(orbit) == 2 and is_list(r) and is_list(v) ->
          state =
            StateVector.new!(
              Arguments.vector!(r, "position_km"),
              Arguments.vector!(v, "velocity_km_s"),
              epoch,
              Frame.earth_inertial_j2000()
            )

          {Orbit.mean(state, true), state, nil}

        %{"mean_argument_of_latitude_deg" => u} ->
          mean = Orbit.initial(Map.delete(orbit, "mean_argument_of_latitude_deg"), epoch)

          s =
            Map.put(
              mean,
              :u,
              Orbit.wrap(Arguments.number!(u, "mean_argument_of_latitude_deg", -360, 360) * @rad)
            )

          {state, closure} = Orbit.osculating(s, epoch)
          {s, state, closure}

        _ ->
          raise ArgumentError,
                "expected Cartesian orbit or mean elements with mean_argument_of_latitude_deg"
      end

    unless Orbit.apogee(s) <= 2000.000001 and s.i / @rad >= 0.1 and s.i / @rad <= 179.9,
      do: raise(ArgumentError, "outside inclined LEO domain")

    {s, state, closure}
  end

  def run(c, {s, state, closure}, b) do
    if elem(Terminal.geodetic(c.eop, c.epoch, state.position_km), 2) <= c.interface,
      do: raise(ArgumentError, "initial state at or below interface")

    avg = Decay.run(c, s, b, false)

    base = %{
      "status" => "censored",
      "reentry_epoch_s" => nil,
      "remaining_s" => nil,
      "point" => nil,
      "handoff" => nil,
      "averaged_steps" => avg.steps,
      "averaged_density_evaluations" => avg.calls,
      "numerical_steps" => 0,
      "numerical_density_evaluations" => 0
    }

    if avg.t >= c.limit do
      {base, nil}
    else
      {start, err} =
        if avg.t == 0,
          do: {state, closure},
          else: Orbit.osculating(avg.state, Epoch.new!(c.epoch + avg.t, :utc))

      hand = %{
        "elapsed_s" => avg.t,
        "mode" => if(avg.t == 0, do: "direct", else: "averaged"),
        "mean_state" =>
          Map.put(
            Orbit.sample(avg.state, avg.t),
            "mean_argument_of_latitude_deg",
            avg.state.u / @rad
          ),
        "closure" => err
      }

      {last, stats} = Terminal.fly(c, start, b, c.limit - avg.t)

      row = %{
        base
        | "handoff" => hand,
          "numerical_steps" => stats.accepted,
          "numerical_density_evaluations" => stats.stage_rhs + stats.initial_rhs + stats.dense_rhs
      }

      if last do
        t = Epoch.to_seconds(last.epoch)

        {%{
           row
           | "status" => "reentered",
             "remaining_s" => t - c.epoch,
             "reentry_epoch_s" => t,
             "point" => Terminal.point(c.eop, t, last.position_km)
         }, last}
      else
        {row, nil}
      end
    end
  end
end
