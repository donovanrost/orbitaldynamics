defmodule Orbital.Attitude.Motion.Wait do
  @moduledoc "Declared operating modes for rest intervals and optional two-leg parking maneuvers."
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Attitude.Motion

  def new!(config, modes) when is_map(config) do
    required = ~w(hold_mode switch_mode initial_mode entry_s exit_s minimum_dwell_s)
    optional = ~w(park_quaternion_wxyz park_minimum_dwell_s)

    unless Enum.sort(Map.keys(config)) in [Enum.sort(required), Enum.sort(required ++ optional)],
      do: raise(ArgumentError, "invalid wait policy fields")

    Enum.each(~w(hold_mode switch_mode initial_mode), fn key ->
      unless Map.has_key?(modes, Arguments.id!(config[key])),
        do: raise(ArgumentError, "wait policy names undeclared #{key}")
    end)

    Enum.each(~w(entry_s exit_s minimum_dwell_s park_minimum_dwell_s), fn key ->
      if Map.has_key?(config, key), do: Arguments.number!(config[key], key, 0, 1.0e9)
    end)

    if Map.has_key?(config, "park_quaternion_wxyz") do
      q = config["park_quaternion_wxyz"]
      Quaternion.new!(q)
      if is_tuple(q), do: Map.put(config, "park_quaternion_wxyz", Tuple.to_list(q)), else: config
    else
      config
    end
  end

  def new!(_, _), do: raise(ArgumentError, "wait policy requires a mode and timing declaration")

  def activity_end(point, policy, id, request) do
    if policy.assets[id][:wait_policy] do
      path = policy.path_constraints.assets[id]
      mode = path.activity_modes[request]
      Map.put(point, "source_mode", Map.get(Map.get(path, :base_modes, %{}), mode, mode))
    else
      point
    end
  end

  def plan(source, dest, limits, position, config) do
    initial? =
      match?(%{epoch: _}, limits[:initial]) and
        source["epoch_s"] == Orbital.Foundation.Epoch.to_seconds(limits.initial.epoch)

    source_mode = source["source_mode"] || (initial? && config["initial_mode"])
    kinematic = Map.delete(limits, :rigid_body)

    with {:ok, direct} <- Motion.direct_transition(source, dest, kinematic, position) do
      result =
        case position do
          :terminal ->
            terminal(
              direct,
              config,
              source_mode,
              Map.get(dest, "terminal_mode", config["hold_mode"])
            )

          :before_slew ->
            already? = source_mode == config["hold_mode"] and direct["brake_s"] == 0
            park_or_hold(direct, source, dest, kinematic, config, already?)
        end

      with {:ok, selected} <- result do
        selected =
          if limits[:agility] && selected["hold_placement"] != "parked" do
            extra = selected["required_s"] - direct["required_s"]
            update_in(selected, ["wheel_timing", "zero_momentum_required_s"], &(&1 + extra))
          else
            selected
          end

        Motion.check_torque(selected, limits)
      end
    end
  end

  defp terminal(plan, config, source_mode, terminal_mode) do
    entry = if source_mode == terminal_mode, do: 0, else: config["entry_s"]
    [brake | tail] = plan["phases"]
    {hold, moving} = List.pop_at(tail, -1)

    cond do
      entry == 0 ->
        {:ok, Map.put(plan, "hold_placement", "terminal")}

      duration(hold) < entry ->
        {:infeasible,
         Map.merge(plan, %{
           "status" => "violated",
           "reason" => "insufficient_terminal_mode_entry_time"
         })}

      true ->
        # Switch at rest after braking. Retain the terminal optics and mode on
        # every subsequent slew phase, and shorten the final hold by the switch time.
        switch = entry_window(hd(moving), entry, config, "terminal")
        brake = if source_mode, do: Map.put(brake, "mode_name", source_mode), else: brake
        moving = Enum.map(moving, &shift(&1, entry))
        hold = %{hold | "starts_after_s" => hold["starts_after_s"] + entry}
        phases = [brake] ++ switch ++ moving ++ [hold]

        {:ok,
         Map.merge(plan, %{
           "phases" => phases,
           "hold_placement" => "terminal",
           "required_s" => plan["required_s"] + entry,
           "time_margin_s" => duration(hold)
         })}
    end
  end

  defp park_or_hold(plan, source, dest, limits, config, initial_hold?) do
    park = config["park_quaternion_wxyz"]
    entry = if initial_hold?, do: 0, else: config["entry_s"]
    exit_time = config["exit_s"]
    [_, hold | _] = plan["phases"]

    {parked, reason} =
      cond do
        is_nil(park) ->
          {nil, "no_park_declared"}

        plan["available_s"] < config["park_minimum_dwell_s"] + entry + exit_time ->
          {nil, "insufficient_park_dwell"}

        Quaternion.distance_deg(park, hold["quaternion_wxyz"]) <= 1.0e-9 ->
          {nil, "already_at_park_attitude"}

        true ->
          {park_plan(source, dest, limits, config, entry), "park_maneuvers_and_dwell_do_not_fit"}
      end

    cond do
      parked ->
        parked

      duration(hold) > 0 and duration(hold) >= entry + config["minimum_dwell_s"] + exit_time ->
        [brake, hold | rest] = plan["phases"]
        phases = [brake] ++ windows(hold, config, entry, exit_time, "in_place") ++ rest

        {:ok,
         Map.merge(plan, %{
           "phases" => phases,
           "hold_placement" => "in_place_standby",
           "park_decision" => reason,
           "required_s" => plan["required_s"] + entry + exit_time,
           "time_margin_s" => duration(hold) - entry - exit_time
         })}

      true ->
        {:ok,
         Map.merge(plan, %{"hold_placement" => "in_place_active", "park_decision" => reason})}
    end
  end

  # Solve each leg with the same rate, acceleration and wheel envelopes as a direct
  # acquisition. The terminal layout puts the first leg at the start of the gap;
  # the before-slew layout puts the second at the end, both on the same time origin.
  defp park_plan(source, dest, limits, config, entry) do
    park = %{
      "quaternion_wxyz" => config["park_quaternion_wxyz"],
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }

    with {:ok, incoming} <-
           Motion.direct_transition(
             source,
             Map.put(park, "epoch_s", dest["epoch_s"]),
             limits,
             :terminal
           ),
         {:ok, outgoing} <-
           Motion.direct_transition(
             Map.put(park, "epoch_s", source["epoch_s"]),
             dest,
             limits,
             :before_slew
           ),
         hold = List.last(incoming["phases"]),
         [_, outgoing_hold | departure] = outgoing["phases"],
         hold = %{hold | "ends_after_s" => outgoing_hold["ends_after_s"]},
         switch_time = entry + config["exit_s"],
         true <-
           duration(hold) >=
             switch_time + max(config["minimum_dwell_s"], config["park_minimum_dwell_s"]) do
      [brake | arrival] = Enum.drop(incoming["phases"], -1)

      brake =
        if source["source_mode"],
          do: Map.put(brake, "mode_name", source["source_mode"]),
          else: brake

      [stopped | _] = arrival
      switch = entry_window(stopped, entry, config, "to_park")

      arrival =
        Enum.map(arrival, fn phase ->
          shift(phase, entry) |> Map.put("mode_name", config["hold_mode"])
        end)

      hold = %{hold | "starts_after_s" => hold["starts_after_s"] + entry}

      phases =
        leg([brake], "to_park") ++
          switch ++
          leg(arrival, "to_park") ++
          windows(hold, config, 0, config["exit_s"], "park") ++ leg(departure, "from_park")

      plan =
        Enum.reduce(~w(slew_angle_deg slew_s settling_s), outgoing, fn field, acc ->
          Map.put(acc, field, incoming[field] + outgoing[field])
        end)
        |> Map.merge(%{
          "phases" => phases,
          "hold_placement" => "parked",
          "park_decision" => "both_maneuvers_and_minimum_dwell_fit",
          "required_s" => incoming["required_s"] + outgoing["required_s"] + switch_time,
          "brake_s" => incoming["brake_s"],
          "peak_rate_deg_s" => max(incoming["peak_rate_deg_s"], outgoing["peak_rate_deg_s"]),
          "time_margin_s" => duration(hold) - config["exit_s"],
          "max_accel_deg_s2" => max(incoming["max_accel_deg_s2"], outgoing["max_accel_deg_s2"])
        })

      plan =
        if limits[:agility] do
          left = incoming["wheel_timing"]
          right = outgoing["wheel_timing"]

          Map.put(plan, "wheel_timing", %{
            "to_park" => left,
            "from_park" => right,
            "zero_momentum_required_s" =>
              left["zero_momentum_required_s"] + right["zero_momentum_required_s"] + switch_time,
            "gap_impulse_bound_nms" => left["gap_impulse_bound_nms"],
            "momentum_margin_nms" =>
              Enum.zip_with(left["momentum_margin_nms"], right["momentum_margin_nms"], &min/2),
            "torque_margin_nm" =>
              Enum.zip_with(left["torque_margin_nm"], right["torque_margin_nm"], &min/2)
          })
        else
          plan
        end

      {:ok, plan}
    else
      _ -> nil
    end
  end

  defp shift(phase, offset) do
    %{
      phase
      | "starts_after_s" => phase["starts_after_s"] + offset,
        "ends_after_s" => phase["ends_after_s"] + offset
    }
  end

  defp entry_window(_, time, _, _) when time == 0, do: []

  defp entry_window(stopped, time, config, leg) do
    [
      Map.merge(stopped, %{
        "kind" => "hold",
        "ends_after_s" => stopped["starts_after_s"] + time,
        "angular_acceleration_inertial_deg_s2" => [0, 0, 0],
        "mode_name" => config["switch_mode"],
        "mode_window" => "enter",
        "leg" => leg
      })
    ]
  end

  defp leg(phases, name), do: Enum.map(phases, &Map.put(&1, "leg", name))

  defp windows(hold, config, entry, exit_time, placement) do
    start = hold["starts_after_s"]
    stop = hold["ends_after_s"]

    for {a, b, mode, purpose} <- [
          {start, start + entry, config["switch_mode"], "enter"},
          {start + entry, stop - exit_time, config["hold_mode"], "dwell"},
          {stop - exit_time, stop, config["switch_mode"], "exit"}
        ],
        b > a do
      Map.merge(hold, %{
        "starts_after_s" => a,
        "ends_after_s" => b,
        "mode_name" => mode,
        "leg" => placement,
        "mode_window" => purpose
      })
    end
  end

  defp duration(phase), do: phase["ends_after_s"] - phase["starts_after_s"]
end
