defmodule Orbital.Astro.Propagators.Numerical.Samples do
  @moduledoc false
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.BurnDynamics
  alias Orbital.Astro.Propagators.Numerical.{RK4, Stepper, Variational}

  def fixed(max_step), do: {RK4, %{mode: :fixed_step, max_step_s: max_step}}

  def initial(scenario, {module, options}, plan \\ nil) do
    cursor = %{
      state: scenario.initial_state,
      reference_epoch: scenario.initial_state.epoch,
      elapsed_s: 0.0,
      controller: options,
      index: -1
    }

    cursor =
      if is_nil(plan) do
        cursor
      else
        Map.merge(cursor, %{burn_events: plan.events, mass_segment: plan.initial, parameters: []})
      end

    if Stepper.implemented?(module),
      do: module.init(Map.put(cursor, :stepper, module), scenario),
      else: cursor
  end

  def augmented_initial(scenario, integrator, n, params \\ [], plan \\ nil) do
    cursor = initial(scenario, integrator, plan)

    cursor =
      if Map.has_key?(cursor, :parameters), do: %{cursor | parameters: params}, else: cursor

    {rs, vs} = columns = Variational.initial(n)
    cursor = Map.put(cursor, :columns, columns)

    case cursor do
      %{y: {r, v}} -> %{cursor | y: {[r | rs], [v | vs]}}
      _ -> cursor
    end
  end

  def collect_augmented(times, cursor, rhs, module, anchors) do
    Enum.reduce_while(times, {[], [], cursor}, fn
      time, {[state | _] = states, [matrix | _] = matrices, %{elapsed_s: previous} = cursor}
      when time == previous ->
        {:cont, {[state | states], [matrix | matrices], cursor}}

      time, {states, matrices, prev} ->
        case checked_sample(prev, time, rhs, module) do
          {:ok, next} ->
            # Off-grid RK samples branch from the preceding fixed anchor. They
            # never change the integration path of subsequent covariance queries.
            anchor = if anchors == :all or MapSet.member?(anchors, time), do: next, else: prev

            {:cont,
             {[next.state | states], [Variational.matrix(next.columns) | matrices], anchor}}

          {:error, reason} ->
            {:halt, {:error, reason, prev}}
        end
    end)
    |> case do
      {states, matrices, last} when is_list(states) ->
        {:ok, Enum.reverse(states), Enum.reverse(matrices), last}

      error ->
        error
    end
  end

  def collect(scenario, rhs, {module, _} = integrator, plan \\ nil) do
    times = Scenario.sample_times(scenario.duration_s, scenario.output_step_s, :stream)
    collect_times(times, initial(scenario, integrator, plan), rhs, module)
  end

  def collect_times(times, cursor, rhs, module) do
    Enum.reduce_while(times, {[], cursor}, fn time, {states, previous} ->
      case checked_sample(previous, time, rhs, module) do
        {:ok, next} -> {:cont, {[next.state | states], next}}
        {:error, reason} -> {:halt, {:error, reason, previous}}
      end
    end)
    |> case do
      {states, last} -> {:ok, Enum.reverse(states), last}
      error -> error
    end
  end

  def stream(scenario, rhs, {module, _} = integrator, model, plan) do
    Scenario.sample_times(scenario.duration_s, scenario.output_step_s, :stream)
    |> Stream.transform(initial(scenario, integrator, plan), fn time, previous ->
      next = unwrap!(checked_sample(previous, time, rhs, module), model)

      {[next.state], next}
    end)
  end

  @doc false
  def unwrap!({:ok, value}, _), do: value

  def unwrap!({:error, {:invalid_state, :position_km}}, model),
    do: raise(ArithmeticError, "#{model} propagation requires non-zero radius")

  def unwrap!({:error, _reason}, _), do: raise(ArithmeticError)

  defp checked_sample(cursor, time, rhs, module) do
    scheduled(cursor, time, rhs, module)
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  catch
    {:maneuver_error, reason} -> {:error, reason}
  end

  # Force callbacks receive absolute model seconds. Keep burn boundaries on the elapsed mesh.
  defp model_segment(c, segment),
    do: %{segment | time: Orbital.Foundation.Epoch.to_seconds(c.reference_epoch) + segment.time}

  defp scheduled(%{burn_events: events} = c, target, rhs, module) do
    segment_rhs = BurnDynamics.segment(rhs, model_segment(c, c.mass_segment), c.parameters)

    case events do
      [] ->
        sample(c, target, segment_rhs, module)

      [{stop, event} | rest] ->
        limited = if Map.has_key?(c, :duration), do: %{c | duration: stop}, else: c

        with {:ok, next} <- sample(limited, min(target, stop), segment_rhs, module) do
          next = if Map.has_key?(c, :duration), do: %{next | duration: c.duration}, else: next

          if target < stop do
            {:ok, next}
          else
            right = BurnDynamics.segment(rhs, model_segment(c, event.after), c.parameters)
            old = sample_pair(next)

            y =
              Enum.reduce(event.actions, old, fn a, y -> BurnDynamics.jump(y, a, c.parameters) end)

            y =
              BurnDynamics.timing(
                y,
                old,
                event.actions,
                Orbital.Foundation.Epoch.to_seconds(next.state.epoch),
                segment_rhs,
                right,
                c.parameters
              )

            next = install_boundary(next, old, y, event)
            next = %{next | burn_events: rest, mass_segment: event.after}

            if target == stop,
              do: {:ok, next},
              else: scheduled(%{next | index: c.index}, target, rhs, module)
          end
        end
    end
  end

  defp scheduled(c, target, rhs, module), do: sample(c, target, rhs, module)

  defp sample_pair(%{columns: {rs, vs}, state: s}),
    do: {[s.position_km | rs], [s.velocity_km_s | vs]}

  defp sample_pair(%{state: s}), do: {s.position_km, s.velocity_km_s}

  defp install_boundary(c, old, y, event) do
    {r, v, c} =
      case y do
        {[r | rs], [v | vs]} -> {r, v, %{c | columns: {rs, vs}}}
        {r, v} -> {r, v, c}
      end

    c = %{c | state: %{c.state | position_km: r, velocity_km_s: v}}

    if Map.has_key?(c, :node) do
      c =
        if c.controller.settings.retain_steps > 0 do
          cond do
            Enum.any?(event.actions, &match?({:impulse, _}, &1)) ->
              %{c | jumps: [{c.node, {old, y}} | c.jumps]}

            old != y ->
              Map.update(c, :switch_limits, [{c.node, {old, y}}], &[{c.node, {old, y}} | &1])

            true ->
              c
          end
        else
          c
        end

      %{c | first: nil, switch_values: nil, y: y}
    else
      c
    end
  end

  defp sample(c, time, {:known_breaks, rhs, callbacks} = wrapped, module) do
    t = Orbital.Foundation.Epoch.to_seconds(c.state.epoch)
    origin = Map.get(c, :origin, t - c.elapsed_s)
    horizon = Map.get(c, :duration, time)

    case Orbital.Astro.Propagators.Numerical.KnownBreaks.next(callbacks, t, origin + horizon) do
      nil ->
        sample(c, time, rhs, module)

      stop ->
        offset = stop - origin
        limited = if Map.has_key?(c, :duration), do: %{c | duration: offset}, else: c
        left = Orbital.Astro.Propagators.Numerical.KnownBreaks.left(rhs, stop)

        with {:ok, reached} <- sample(limited, min(time, offset), left, module) do
          fresh =
            if Map.has_key?(c, :duration) do
              restored = %{reached | duration: c.duration}
              if restored.node == offset, do: %{restored | first: nil}, else: restored
            else
              reached
            end

          if time > offset,
            do: sample(%{fresh | index: fresh.index - 1}, time, wrapped, module),
            else: {:ok, fresh}
        end
    end
  end

  defp sample(%{stepper: module} = cursor, time, rhs, module),
    do: module.sample(cursor, time, rhs)

  defp sample(cursor, time, rhs, module) do
    with {:ok, next} <- advance(cursor, time, rhs, module),
         do: {:ok, %{next | index: cursor.index + 1}}
  end

  defp advance(%{elapsed_s: elapsed} = cursor, time, _, _) when elapsed == time, do: {:ok, cursor}

  defp advance(cursor, time, rhs, module) do
    state = cursor.state

    {r, v} =
      case cursor do
        %{columns: {rs, vs}} -> {[state.position_km | rs], [state.velocity_km_s | vs]}
        _ -> {state.position_km, state.velocity_km_s}
      end

    y = {Orbital.Foundation.Epoch.to_seconds(state.epoch), r, v}

    with {:ok, {_t, r, v}, controller} <-
           module.advance(rhs, cursor.controller, y, time - cursor.elapsed_s) do
      {cursor, r, v} =
        case {r, v} do
          {[r | rs], [v | vs]} -> {%{cursor | columns: {rs, vs}}, r, v}
          _ -> {cursor, r, v}
        end

      next = %{
        state
        | epoch: Orbital.Foundation.Epoch.add(cursor.reference_epoch, time),
          position_km: r,
          velocity_km_s: v
      }

      {:ok, %{cursor | state: next, controller: controller, elapsed_s: time}}
    end
  end
end
