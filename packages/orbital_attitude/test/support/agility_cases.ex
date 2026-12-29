defmodule Orbital.Attitude.AgilityCases do
  @moduledoc false
  alias Orbital.Attitude.Motion
  alias Motion.{Agility, Allocation, Inertia, KeepOut}
  alias Orbital.Foundation.Quaternion, as: Q

  def model(law, stored \\ 0) do
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
    axes = if law == :triad, do: axes, else: axes ++ [{0.6, 0.8, 0}, {0, 0.6, 0.8}, {0.8, 0, 0.6}]
    n = length(axes)
    caps = Tuple.duplicate(0.2, n)

    Agility.new(%{
      axes: axes,
      capacity: caps,
      motor: Tuple.duplicate(0.1, n),
      inertia: Inertia.new!(Inertia.diagonal([2, 3, 4])),
      initial: put_elem(Tuple.duplicate(0, n), 0, stored),
      disturbance: {0, 0, 0},
      allocator:
        Allocation.prepare(axes, caps, if(law == :minimax, do: "minimax", else: "pseudoinverse")),
      momentum_headroom_fraction: 0.1,
      torque_headroom_fraction: 0.2
    })
  end

  def scenario(model, gap, instrument \\ nil) do
    cone = %{id: "sensor", axis: {1, 0, 0}, reference: {1, 0, 0}, low: 10, high: 180}

    limits = %{
      max_rate_deg_s: 4,
      max_accel_deg_s2: 1,
      settling_s: 1,
      agility: model,
      keep_out: KeepOut.new!([cone], instrument: instrument)
    }

    {pose(-45, 0), pose(45, gap), limits}
  end

  defp pose(angle, time),
    do: %{
      "epoch_s" => time,
      "quaternion_wxyz" => Tuple.to_list(Q.increment({0, 0, angle})),
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }

  def plan(model, gap) do
    {p, q, l} = scenario(model, gap)
    Motion.transition(p, q, l)
  end
end
