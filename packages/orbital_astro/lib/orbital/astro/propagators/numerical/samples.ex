defmodule Orbital.Astro.Propagators.Numerical.Samples do
  @moduledoc false
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.ManeuverSupport
  alias Orbital.Astro.Propagators.Numerical.{RK4, Stepper, Variational}

  def fixed(max_step), do: {RK4, %{mode: :fixed_step, max_step_s: max_step}}

  def initial(scenario, {module, options}) do
    cursor = %{
      state: scenario.initial_state,
      elapsed_s: 0.0,
      burns: ManeuverSupport.elapsed_burns(scenario),
      controller: options,
      index: -1
    }

    if Stepper.implemented?(module),
      do: module.init(Map.put(cursor, :stepper, module), scenario),
      else: cursor
  end

  def augmented_initial(scenario, integrator, n) do
    cursor = initial(scenario, integrator)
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

  def collect(scenario, rhs, {module, _} = integrator) do
    times = Scenario.sample_times(scenario.duration_s, scenario.output_step_s, :stream)
    collect_times(times, initial(scenario, integrator), rhs, module)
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

  def stream(scenario, rhs, {module, _} = integrator, model) do
    Scenario.sample_times(scenario.duration_s, scenario.output_step_s, :stream)
    |> Stream.transform(initial(scenario, integrator), fn time, previous ->
      next = unwrap!(sample(previous, time, rhs, module), model)

      {[next.state], next}
    end)
  end

  @doc false
  def unwrap!({:ok, value}, _), do: value

  def unwrap!({:error, {:invalid_state, :position_km}}, model),
    do: raise(ArithmeticError, "#{model} propagation requires non-zero radius")

  def unwrap!({:error, _reason}, _), do: raise(ArithmeticError)

  defp checked_sample(cursor, time, rhs, module) do
    sample(cursor, time, rhs, module)
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  end

  defp sample(c, time, {:known_breaks, rhs, callbacks} = wrapped, module) do
    t = c.state.epoch.seconds_since_j2000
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
    with {:ok, next} <- advance_burns(cursor, time, rhs, module),
         do: {:ok, %{next | index: cursor.index + 1}}
  end

  defp advance_burns(%{burns: []} = cursor, time, rhs, module),
    do: advance(cursor, time, rhs, module)

  defp advance_burns(cursor, time, rhs, module) do
    {state, burns} = ManeuverSupport.apply_due_burns(cursor.state, cursor.elapsed_s, cursor.burns)
    cursor = %{cursor | state: state, burns: burns}

    case burns do
      [{burn_time, _} | _] when burn_time <= time ->
        with {:ok, next} <- advance(cursor, burn_time, rhs, module),
             do: advance_burns(next, time, rhs, module)

      _ ->
        advance(cursor, time, rhs, module)
    end
  end

  defp advance(%{elapsed_s: elapsed} = cursor, time, _, _) when elapsed == time, do: {:ok, cursor}

  defp advance(cursor, time, rhs, module) do
    state = cursor.state

    {r, v} =
      case cursor do
        %{columns: {rs, vs}} -> {[state.position_km | rs], [state.velocity_km_s | vs]}
        _ -> {state.position_km, state.velocity_km_s}
      end

    y = {state.epoch.seconds_since_j2000, r, v}

    with {:ok, {t, r, v}, controller} <-
           module.advance(rhs, cursor.controller, y, time - cursor.elapsed_s) do
      {cursor, r, v} =
        case {r, v} do
          {[r | rs], [v | vs]} -> {%{cursor | columns: {rs, vs}}, r, v}
          _ -> {cursor, r, v}
        end

      next = %{
        state
        | epoch: %{state.epoch | seconds_since_j2000: t},
          position_km: r,
          velocity_km_s: v
      }

      {:ok, %{cursor | state: next, controller: controller, elapsed_s: time}}
    end
  end
end
