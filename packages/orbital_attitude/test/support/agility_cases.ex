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

defmodule Orbital.Attitude.AgilityWorker do
  @moduledoc false
  alias Orbital.Attitude.{AgilityCases, Motion, Native}
  alias Motion.Agility

  def identity do
    nif = Path.join(:code.priv_dir(:orbital_attitude), "dynamics.so")

    {:erlang.system_info(:system_architecture), :erlang.system_info(:version),
     Enum.map(
       [
         Native,
         Motion,
         Agility,
         Motion.Envelope,
         Motion.KeepOut.Arc,
         Motion.KeepOut.Planner,
         Motion.KeepOut.Search,
         Orbital.Attitude.Alignment,
         AgilityCases,
         __MODULE__
       ],
       & &1.module_info(:md5)
     ), :crypto.hash(:sha256, File.read!(nif))}
  end

  # Same mount, look vectors and inertial momentum as the Cargo consumer.
  def opportunities(build) do
    if identity() != build, do: raise(ArgumentError, "incompatible worker")
    h = :math.sqrt(0.5)
    mount = {h, 0.0, -h, 0.0}

    pose = fn look, epoch ->
      {:ok, q} = Orbital.Attitude.Alignment.from_direction(look, {0, 0, -1})

      %{
        "epoch_s" => epoch,
        "quaternion_wxyz" => Tuple.to_list(Orbital.Foundation.Quaternion.multiply(q, mount)),
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }
    end

    {_, _, limits} = AgilityCases.scenario(AgilityCases.model(:triad), 150)
    from = pose.({1, -1, 0}, 0)
    crossing = pose.({1, 1, 0}, 150)

    [
      Motion.transition(from, pose.({0, -1, 0}, 60), limits),
      Motion.transition(from, crossing, limits),
      Motion.transition(from, %{crossing | "epoch_s" => 30}, limits),
      Motion.transition(Map.put(from, :momentum, {0, 0, 0.19}), crossing, limits)
    ]
  end

  def run({index, model, gap}, build) do
    if identity() != build, do: raise(ArgumentError, "incompatible worker")
    axes = [{1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, 0}]
    results = Agility.limits_for_axes(model, axes, 4, 2)
    plan = AgilityCases.plan(model, gap)
    {index, results, plan}
  end
end

defmodule Orbital.Attitude.EnvelopeCases do
  @moduledoc false
  alias Orbital.Attitude.AgilityCases
  alias Orbital.Attitude.Motion.{Agility, Allocation}

  def standalone(m) do
    z = {0, 0, 1}

    Orbital.Attitude.Motion.Envelope.evaluate(m, [
      {:slew, {0, 0, 0.04}, z, 90, 8, 3},
      {:slew, {0, 0, 0.19}, z, 90, 8, 3},
      {:slew, {0, 0, 0.04}, {0, 0, -1}, 90, 8, 3},
      {:brake, {0, 0, 0.04}, z, 9, 8, 3}
    ])
  end

  def model(:four, disturbance) do
    h = AgilityCases.model(:minimax).hardware
    axes = Enum.take(h.axes, 4)
    caps = Tuple.duplicate(0.2, 4)

    Agility.new(%{
      h
      | axes: axes,
        capacity: caps,
        motor: Tuple.duplicate(0.1, 4),
        initial: {0.04, 0, 0, 0},
        disturbance: disturbance,
        allocator: Allocation.prepare(axes, caps, "minimax")
    })
  end

  def model(law, disturbance) do
    h = AgilityCases.model(law, 0.04).hardware
    Agility.new(%{h | disturbance: disturbance})
  end
end
