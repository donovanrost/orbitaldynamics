defmodule Orbital.MissionAnalysis.Resource.NativeWheels do
  @moduledoc false
  alias Orbital.Foundation.{Quaternion, Vector3}
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Native.KernelV10
  alias Orbital.MissionAnalysis.Resource.NativeGrid

  # With zero body rate and acceleration the motor demand is constant.
  # A minimax allocator can still change region as rotor momentum evolves.
  def prepare(%{allocator: {kind, rows}} = s) when kind in [:unique, :pinv] do
    axes =
      for {{axis, row, key}, i} <- Enum.with_index(Enum.zip([s.axes, rows, s.keys])) do
        torque = elem(s.motor, i) - abs(Vector3.dot(row, s.disturbance))

        {key, "wheel_#{i + 1}_momentum", "wheel_#{i + 1}_motor_torque", torque, axis, row,
         elem(s.capacity, i)}
      end

    if Enum.all?(axes, &(elem(&1, 3) >= -1.0e-12)), do: {s, kind == :pinv, axes}
  end

  def prepare(_), do: nil

  def advance({s, differential, axes}, frame, grid, segment, {acc, cache} = pair, scalar) do
    {span, n} = Map.fetch!(grid.counts, {segment.start, segment.stop})

    with true <- acc.last == segment.start and acc.first_issue == :null and n > 1,
         true <- segment.mode != nil and segment.activity_type != "momentum_unload",
         nil <- s.unload_modes[segment.mode["name"]],
         :enabled <- Budget.replay_gate(n),
         true <- cache.resource.evaluations + n <= cache.resource.policy.max_evaluations,
         {:fixed, q} <- NativeGrid.pose(segment, frame),
         result when is_list(result) <-
           replay(span, grid.edges, q, s.disturbance, differential, axes, acc.state) do
      Budget.settle_replay!(n)
      Budget.count_stage("wheels_native_hold", n)
      next = Enum.zip_reduce(axes, result, acc, &merge/3)

      {%{next | last: segment.stop, propagated: acc.propagated + n},
       update_in(cache.resource.evaluations, &(&1 + n))}
    else
      _ -> scalar.(0, pair)
    end
  end

  defp replay(span, edges, q, disturbance, differential, axes, state) do
    rotors =
      for {key, _, _, _, axis, row, limit} <- axes, do: {axis, row, Map.fetch!(state, key), limit}

    # The fixed pointing already includes Wheels.interval's first normalization.
    torque = Quaternion.rotate(q, disturbance)

    Budget.time_stage("wheels_kernel", fn ->
      KernelV10.wheel_hold(span, edges, Quaternion.new!(q), torque, differential, rotors)
    end)
  end

  defp merge({key, momentum, motor, torque, _, _, capacity}, {last, low, high, peak}, acc) do
    extrema =
      Map.update!(acc.extrema, key, fn range ->
        %{"min" => min(range["min"], low), "max" => max(range["max"], high)}
      end)

    margins =
      acc.margins
      |> update_in([momentum, "margin"], &min(&1, capacity - peak))
      |> update_in([motor, "margin"], &min(&1, torque))

    %{acc | state: Map.put(acc.state, key, last), extrema: extrema, margins: margins}
  end
end
