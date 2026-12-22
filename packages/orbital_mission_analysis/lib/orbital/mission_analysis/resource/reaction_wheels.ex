defmodule Orbital.MissionAnalysis.Resource.ReactionWheels do
  @moduledoc "Rank-three arrays of ideal wheels with signed rotor momentum, motor torque and declared external unloading torque. Prescribed attitude and sampled capacity checks, not closed-loop control."
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Foundation.Arguments
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.MissionAnalysis.Path.Result
  alias Orbital.Foundation.Vector3, as: V

  def id, do: "mission_analysis.resource.reaction_wheels"

  @doc "Binding inputs and limits of this model for component fidelity reports."
  def fidelity_declaration,
    do: %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "wheel_array_momentum.v2"},
      "component_kinds" => ["reaction_wheel"],
      "binding_parameters" => %{
        "momentum_capacity_nms" => %{
          "unit" => "N.m.s",
          "required" => true,
          "property" => "momentum_capacity",
          "description" =>
            "Signed rotor momentum capacity and optional nominal eigenaxis slew rate limit."
        },
        "max_motor_torque_nm" => %{
          "unit" => "N.m",
          "required" => true,
          "property" => "available_torque",
          "description" =>
            "Constant motor torque capacity and optional nominal eigenaxis acceleration limit at zero total system momentum."
        }
      },
      "not_represented" => [
        %{
          "id" => "speed",
          "description" =>
            "Momentum is checked directly, without rotor speed conversion or a separate speed limit.",
          "properties" => ["max_speed", "rotor_inertia"],
          "conditions" => []
        },
        %{
          "id" => "friction",
          "description" => "Bearing friction is omitted.",
          "properties" => ["bearing_friction"],
          "conditions" => []
        },
        %{
          "id" => "jitter",
          "description" => "Imbalance and wheel-induced jitter are omitted.",
          "properties" => ["imbalance", "jitter"],
          "conditions" => []
        },
        %{
          "id" => "motor_power",
          "description" => "Motor power consumption is omitted.",
          "properties" => ["motor_power", "equipment_input_power"],
          "conditions" => []
        },
        %{
          "id" => "torque_speed",
          "description" =>
            "The torque limit is constant throughout the speed range. Optional slew timing uses this limit and momentum capacity for a nominal zero-total-momentum eigenaxis maneuver. Its duration is an upper bound on the fastest unconstrained reorientation under those assumptions.",
          "properties" => ["available_torque"],
          "conditions" => ["speed"]
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "description" => "Part mass does not enter this model.",
          "properties" => ["mass"],
          "conditions" => []
        }
      ]
    }

  @rad :math.pi() / 180
  alias Orbital.MissionAnalysis.Motion.{Allocation, Inertia}

  def prepare(_, _, c) do
    Support.fields!(
      c,
      ~w(wheel_axes_body inertia_tensor_kg_m2 initial_momentum_nms momentum_capacity_nms max_motor_torque_nm disturbance_torque_body_nm max_unload_torque_body_nm unload_modes) ++
        Map.keys(Map.take(c, ~w(allocation momentum_headroom_fraction torque_headroom_fraction))),
      "reaction wheels"
    )

    raw = c["wheel_axes_body"]

    unless is_list(raw) and length(raw) >= 3,
      do: raise(ArgumentError, "at least three wheel axes required")

    n = length(raw)

    axes =
      Enum.map(raw, fn v ->
        a = Arguments.vector!(v, "wheel axis")
        unless abs(V.norm(a) - 1) <= 1.0e-10, do: raise(ArgumentError, "unit wheel axes required")
        V.scale(a, 1 / V.norm(a))
      end)

    inertia = Inertia.new!(c["inertia_tensor_kg_m2"])
    capacity = values!(c["momentum_capacity_nms"], n, "wheel momentum capacity", true)
    motor = values!(c["max_motor_torque_nm"], n, "wheel motor torque", true)
    initial = values!(c["initial_momentum_nms"], n, "initial wheel momentum", false)
    allocator = Allocation.prepare(axes, capacity, Map.get(c, "allocation", "pseudoinverse"))

    if match?({:minimax, _}, allocator) do
      target = Allocation.momentum(allocator, Allocation.body(axes, initial), nil, nil)

      unless Enum.all?(0..(n - 1), fn i ->
               abs(elem(target, i) - elem(initial, i)) <= 1.0e-10 * elem(capacity, i)
             end),
             do:
               raise(ArgumentError, "initial wheel momentum inconsistent with minimax allocation")
    end

    disturbance = Arguments.vector!(c["disturbance_torque_body_nm"], "disturbance torque")

    unload_cap =
      Arguments.vector!(c["max_unload_torque_body_nm"], "external unloading torque capacity")

    unless Enum.all?(Tuple.to_list(unload_cap), &(&1 >= 0)) and is_map(c["unload_modes"]) and
             map_size(c["unload_modes"]) <= 16,
           do:
             raise(
               ArgumentError,
               "bounded unload modes and nonnegative external torque capacity required"
             )

    modes =
      Map.new(c["unload_modes"], fn {name, mode} ->
        Arguments.id!(name)
        Support.fields!(mode, ~w(external_torque_body_nm), "unload mode")
        torque = Arguments.vector!(mode["external_torque_body_nm"], "external unload torque")

        unless Enum.zip(Tuple.to_list(torque), Tuple.to_list(unload_cap))
               |> Enum.all?(fn {v, cap} -> abs(v) <= cap end),
               do: raise(ArgumentError, "unload mode exceeds external torque capacity")

        {name, torque}
      end)

    {:ok,
     %{
       axes: axes,
       allocator: allocator,
       keys: keys(n),
       momentum_headroom_fraction: fraction!(c, "momentum_headroom_fraction"),
       torque_headroom_fraction: fraction!(c, "torque_headroom_fraction"),
       inertia: inertia,
       capacity: capacity,
       motor: motor,
       initial: initial,
       disturbance: disturbance,
       unload_modes: modes
     },
     %{
       "model" => "wheel_array_momentum.v2",
       "comparison_tolerance" => %{"Nm" => 1.0e-12, "Nms" => 1.0e-12},
       "configuration" => c,
       "normalized_wheel_axes_body" => Enum.map(axes, &Tuple.to_list/1),
       "integration" =>
         "inertial total momentum update with midpoint external torque; endpoint attitude/rate separates rotor momentum from body momentum",
       "checks" =>
         "start/midpoint/end rotor momentum and motor torque at each configured resource interval; no continuous certification",
       "limits" => [
         "constant symmetric body inertia and fixed ideal wheel axes",
         "constant body disturbance and declared external unloading torques, not magnetic/thruster feasibility",
         "unloading requires a stationary body and an explicit momentum_unload activity/mode",
         "no wheel speed conversion, motor power model, null-space control or flexible-body dynamics",
         "violated prescribed-path demand is retained for diagnostics, not achievable execution"
       ]
     }}
  end

  defp fraction!(config, key) do
    value = Arguments.number!(Map.get(config, key, 0), key, 0, 1)
    if value == 1, do: raise(ArgumentError, "#{key} must be less than one")
    value
  end

  def replay_deterministic?(_session), do: true

  def keys(n), do: for(i <- 1..n, do: "wheel_#{i}_momentum_nms")
  def initial(s), do: state(s.initial, s.keys)
  def boundaries(_), do: []
  def vector(state), do: vector(state, keys(map_size(state)))
  defp vector(state, keys), do: keys |> Enum.map(&Map.fetch!(state, &1)) |> List.to_tuple()
  defp state(v, keys), do: Map.new(Enum.zip(keys, Tuple.to_list(v)))

  def step(current, input, dt, s) do
    Arguments.number!(dt, "wheel interval duration", 0, 1.0e12)

    if Enum.all?(
         [:kinematics_start, :kinematics_mid, :kinematics_end],
         &is_map(Map.get(input, &1))
       ) do
      evaluate(current, input, dt, s)
    else
      {:ok, current,
       Result.build(
         [
           %CheckResult{
             id: "wheel_kinematics",
             status: :unknown,
             details: %{"reason" => "endpoint_and_midpoint_attitude_rate_acceleration_required"}
           }
         ],
         %{}
       )}
    end
  end

  defp evaluate(current, input, dt, s) do
    start = input.kinematics_start
    mid = input.kinematics_mid
    stop = input.kinematics_end
    h0 = vector(current, s.keys)
    w0 = body_rate(start)
    old = Allocation.body(s.axes, h0)
    body_h0 = V.add(Inertia.mul(s.inertia, w0), old)
    total0 = Q.rotate(Q.new!(start["quaternion_wxyz"]), body_h0)
    mode = input.mode["name"]
    unload = s.unload_modes[mode]
    requested = Map.get(input, :activity_type) == "momentum_unload"

    active =
      unload != nil and requested and input.phase == "activity" and
        get_in(input.mode, ["parameters", "momentum_unloading"]) == true

    stationary =
      Enum.all?(
        [start, mid, stop],
        &(V.norm(Arguments.vector!(&1["angular_velocity_inertial_deg_s"], "unload rate")) <=
            1.0e-8 and
            V.norm(
              Arguments.vector!(&1["angular_acceleration_inertial_deg_s2"], "unload acceleration")
            ) <= 1.0e-8)
      )

    external = V.add(s.disturbance, if(active and stationary, do: unload, else: {0, 0, 0}))
    torque_i = Q.rotate(Q.new!(mid["quaternion_wxyz"]), external)
    total_mid = V.add(total0, V.scale(torque_i, dt / 2))
    total_end = V.add(total0, V.scale(torque_i, dt))
    wm = body_rate(mid)
    w1 = body_rate(stop)
    hm = rotor(s, mid, wm, total_mid, h0, old)
    h1 = rotor(s, stop, w1, total_end, h0, old)
    hs = [h0, hm, h1]

    torques =
      Enum.map(
        [
          {start, w0, old, 1},
          {mid, wm, Allocation.body(s.axes, hm), 1},
          {stop, w1, Allocation.body(s.axes, h1), -1}
        ],
        fn {p, w, rotor_body, side} ->
          a = body_accel(p)

          required =
            V.add(
              Inertia.mul(s.inertia, a),
              V.cross(w, V.add(Inertia.mul(s.inertia, w), rotor_body))
            )

          Allocation.torque(s.allocator, rotor_body, V.subtract(external, required), side)
        end
      )

    checks =
      for axis <- 0..(tuple_size(h0) - 1),
          {values, caps, suffix, unit} <- [
            {hs, s.capacity, "momentum", "Nms"},
            {torques, s.motor, "motor_torque", "Nm"}
          ] do
        peak = Enum.map(values, &abs(elem(&1, axis))) |> Enum.max()
        margin = elem(caps, axis) - peak

        %CheckResult{
          id: "wheel_#{axis + 1}_#{suffix}",
          status:
            if(margin >= -1.0e-12) do
              :supported
            else
              :violated
            end,
          margin: margin,
          margin_unit: unit
        }
      end

    checks =
      checks ++
        [
          %CheckResult{
            id: "unload_mode_declared",
            status:
              if((requested and active) or (not requested and unload == nil)) do
                :supported
              else
                :violated
              end
          },
          %CheckResult{
            id: "unload_stationary_body",
            status:
              if(not active or stationary) do
                :supported
              else
                :violated
              end
          }
        ]

    {:ok, state(h1, s.keys),
     Result.build(checks, %{
       "rotor_momentum_mid_nms" => Tuple.to_list(hm),
       "motor_torque_mid_nm" => torques |> Enum.at(1) |> Tuple.to_list(),
       "disturbance_torque_body_nm" => Tuple.to_list(s.disturbance),
       "applied_unload_torque_body_nm" =>
         if(active and stationary, do: Tuple.to_list(unload), else: [0, 0, 0]),
       "total_inertial_angular_momentum_nms" => Tuple.to_list(total_end)
     })}
  end

  defp rotor(s, p, w, total, h0, old),
    do:
      Allocation.momentum(
        s.allocator,
        V.subtract(
          Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), total),
          Inertia.mul(s.inertia, w)
        ),
        h0,
        old
      )

  defp body_rate(p),
    do:
      p["angular_velocity_inertial_deg_s"]
      |> Arguments.vector!("wheel body rate")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), &1))

  defp body_accel(p),
    do:
      p["angular_acceleration_inertial_deg_s2"]
      |> Arguments.vector!("wheel body acceleration")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), &1))

  defp values!(v, n, label, positive) do
    unless is_list(v) and length(v) == n and
             Enum.all?(v, &(is_number(&1) and (not positive or &1 > 0))),
           do:
             raise(
               ArgumentError,
               "#{label} requires one #{if positive, do: "positive ", else: ""}number per wheel"
             )

    List.to_tuple(Enum.map(v, &Arguments.number!(&1, label, -1.0e15, 1.0e15)))
  end
end
