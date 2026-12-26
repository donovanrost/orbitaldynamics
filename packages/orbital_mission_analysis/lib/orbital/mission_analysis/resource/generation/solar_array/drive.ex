defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Drive do
  @moduledoc false
  alias Orbital.Attitude.Articulation, as: A
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Vector3, as: V

  def initial(drives) do
    Map.new(drives, fn {id, d} ->
      {id,
       %{
         "angles_deg" => Enum.map(d.joints, & &1.initial),
         "rates_deg_s" => List.duplicate(0.0, length(d.joints)),
         "ideal_j_m2" => 0.0,
         "achieved_j_m2" => 0.0,
         "cosine_loss" => :null,
         "travel_s" => 0.0,
         "lag_s" => 0.0,
         "singular_s" => 0.0,
         "commanded_s" => 0.0,
         "joint_limited_s" => 0.0,
         "peak_rate_deg_s" => 0.0,
         "peak_accel_deg_s2" => 0.0
       }}
    end)
  end

  def inertial(d, r) do
    %{
      d
      | normal: Matrix.rotate(r, d.normal),
        joints: Enum.map(d.joints, &%{&1 | axis: Matrix.rotate(r, &1.axis)})
    }
  end

  def step(d, old, mode, id, r, sun, dt, flux, input \\ %{}) do
    drive = inertial(d, r)
    override = get_in(mode, ["parameters", "array_commands", id])
    state = Enum.zip(old["angles_deg"], old["rates_deg_s"])

    {step, elapsed} =
      case input[:shadow_parent] do
        nil ->
          {A.advance(drive, state, sun, dt, override), dt}

        {origin, plans} ->
          p = plans[id]
          elapsed = input.interval_end_s - origin
          mid = Enum.map(p.moves, &A.at(&1, input.epoch_s - origin))

          final =
            for m <- p.moves do
              {x, v, _, _} = A.at(m, elapsed)
              {x, v}
            end

          {%{p | mid: mid, final: final}, elapsed}
      end

    angles = Enum.map(step.mid, &elem(&1, 0))
    normal = A.normal(drive, angles)
    cosine = min(1.0, max(-1.0, V.dot(normal, sun)))
    lag = step.target - max(0.0, cosine) > 1.0e-6

    {speed, accel} =
      Enum.reduce(step.moves, {old["peak_rate_deg_s"], old["peak_accel_deg_s2"]}, fn m, {v, a} ->
        {p, q} = A.peaks(m, elapsed)
        {max(v, p), max(a, q)}
      end)

    {positions, rates} = Enum.unzip(step.final)
    ideal = old["ideal_j_m2"] + flux * max(0.0, step.ideal) * dt
    actual = old["achieved_j_m2"] + flux * max(0.0, cosine) * dt

    new = %{
      "angles_deg" => positions,
      "rates_deg_s" => rates,
      "ideal_j_m2" => ideal,
      "achieved_j_m2" => actual,
      "cosine_loss" => if(ideal > 0, do: 1 - actual / ideal, else: :null),
      "travel_s" => old["travel_s"] + if(step.travel, do: dt, else: 0.0),
      "lag_s" => old["lag_s"] + if(lag, do: dt, else: 0.0),
      "singular_s" => old["singular_s"] + if(step.singular, do: dt, else: 0.0),
      "commanded_s" => old["commanded_s"] + if(step.commanded, do: dt, else: 0.0),
      "joint_limited_s" => old["joint_limited_s"] + if(lag or step.travel, do: dt, else: 0.0),
      "peak_rate_deg_s" => speed,
      "peak_accel_deg_s2" => accel
    }

    evidence = %{
      "angles_deg" => angles,
      "rates_deg_s" => Enum.map(step.mid, &elem(&1, 1)),
      "accelerations_deg_s2" => Enum.map(step.mid, &elem(&1, 2)),
      "ideal_cosine" => step.ideal,
      "setpoint_cosine" => step.target,
      "travel_limited" => step.travel,
      "lag" => lag,
      "singular" => step.singular,
      "commanded" => step.commanded
    }

    {normal, new, evidence}
  end
end
