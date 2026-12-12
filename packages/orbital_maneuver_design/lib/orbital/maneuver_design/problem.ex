defmodule Orbital.ManeuverDesign.Problem do
  @moduledoc """
  An equality targeting problem. Each goal has quantity, target, tolerance
  and either at (elapsed seconds) or window {start, duration, subdivisions}.
  """
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Arguments, Matrix}
  alias Orbital.ManeuverDesign.{Control, Goal}
  @enforce_keys [:scenario, :forces, :integrator, :controls, :goals, :mu]
  defstruct @enforce_keys ++ [seed: :user, impulsive_seed_delta_v_km_s: nil]

  @doc "Starts a design with the scenario's central-body gravitational parameter."
  def new(%Orbital.Astro.Scenario{} = scenario, forces, integrator) do
    %__MODULE__{
      scenario: scenario,
      forces: forces,
      integrator: integrator,
      controls: [],
      goals: [],
      mu: scenario.central_body.mu_km3_s2
    }
  end

  def prepare(p) do
    with true <-
           is_list(p.goals) and p.goals != [] and is_list(p.controls) and
             Enum.all?(p.controls, &is_struct(&1, Control)) and Arguments.finite_number?(p.mu) and
             p.mu > 0,
         {:ok, x, selectors} <- Control.prepare(p.controls, p.scenario) do
      nodes = Enum.map(p.goals, &nodes(&1, p.scenario.duration_s))

      {:ok,
       %{
         problem: p,
         selectors: selectors,
         nodes: nodes,
         times: nodes |> List.flatten() |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
       }, x}
    else
      false -> {:error, :invalid_problem}
      error -> error
    end
  catch
    :invalid_goal -> {:error, :invalid_goal}
  end

  @doc false
  def reference_goals(base, goals) do
    weighted = Enum.map(goals, &nodes(&1, base.scenario.duration_s))
    times = weighted |> List.flatten() |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
    scenario = %{base.scenario | maneuvers: []}

    with {:ok, arc} <- Numerical.propagate_at(scenario, base.forces, base.integrator, times) do
      states = Map.new(Enum.zip(times, arc.states))

      targets =
        Enum.zip_with(goals, weighted, fn goal, nodes ->
          reference =
            Enum.sum_by(nodes, fn {t, w} ->
              case Goal.value_gradient(Map.fetch!(states, t), goal.quantity, base.mu) do
                {:ok, value, _} -> w * value
                {:error, reason} -> throw({:reference, reason})
              end
            end)

          %{goal | target: reference + goal.target}
        end)

      {:ok, targets}
    end
  catch
    :invalid_goal -> {:error, :invalid_goal}
    {:reference, reason} -> {:error, reason}
  end

  defp nodes(%{quantity: _, target: _, tolerance: _} = g, duration) do
    unless Arguments.finite_number?(g.target) and Arguments.finite_number?(g.tolerance) and
             g.tolerance > 0 and is_boolean(Map.get(g, :angular, false)), do: throw(:invalid_goal)

    case g do
      %{window: {t, span}} ->
        nodes(%{g | window: {t, span, 32}}, duration)

      %{window: {t, span, n}}
      when is_number(t) and t >= 0 and is_number(span) and span > 0 and t + span <= duration and
             is_integer(n) and n > 0 and n <= 4096 ->
        unless Goal.averageable?(g.quantity) and not Map.has_key?(g, :at),
          do: throw(:invalid_goal)

        for i <- 0..n, do: {t + span * i / n, if(i in [0, n], do: 0.5 / n, else: 1.0 / n)}

      %{at: t} when is_number(t) and t >= 0 and t <= duration and not is_map_key(g, :window) ->
        [{t, 1.0}]

      _ ->
        throw(:invalid_goal)
    end
  end

  defp nodes(_, _), do: throw(:invalid_goal)

  def evaluate(ctx, x) do
    p = ctx.problem
    {s, columns} = Control.apply_values(p.scenario, p.controls, x, ctx.selectors)
    origin = s.initial_state.epoch.seconds_since_j2000
    adjustable = MapSet.new(p.controls, & &1.burn_id)

    last =
      s.maneuvers
      |> Enum.filter(&MapSet.member?(adjustable, &1.id))
      |> Enum.map(&(&1.epoch.seconds_since_j2000 - origin + Map.get(&1, :duration_s, 0)))
      |> Enum.max()

    with true <- hd(ctx.times) > last,
         :ok <- ordered(s.maneuvers, p.scenario.maneuvers),
         {us, {:ok, result}} <-
           :timer.tc(fn ->
             Numerical.propagate_variational_at(s, p.forces, p.integrator, ctx.times,
               parameters: ctx.selectors
             )
           end) do
      samples =
        Enum.zip([ctx.times, result.trajectory.states, result.stm])
        |> Map.new(fn {t, state, flat} ->
          {t,
           {state,
            Enum.chunk_every(flat, 6 + length(ctx.selectors))
            |> Enum.map(&Enum.drop(&1, 6))
            |> Matrix.transpose()}}
        end)

      rows =
        Enum.zip_with(p.goals, ctx.nodes, fn g, nodes ->
          {value, grad} =
            Enum.reduce(nodes, {0.0, Matrix.zeros(length(columns))}, fn {t, w}, {total, sum} ->
              {state, sensitivity} = samples[t]

              case Goal.value_gradient(state, g.quantity, p.mu) do
                {:ok, v, d} ->
                  {total + w * v,
                   Enum.zip_with(
                     sum,
                     Matrix.mv(columns, Matrix.mv(sensitivity, d)),
                     &(&1 + w * &2)
                   )}

                {:error, reason} ->
                  throw({:goal, reason})
              end
            end)

          residual =
            Goal.residual(value, g.target, Map.get(g, :angular, Goal.angular?(g.quantity)))

          %{
            value: value,
            residual: residual,
            scaled: residual / g.tolerance,
            jacobian: Enum.zip_with(grad, p.controls, &(&1 * &2.scale / g.tolerance))
          }
        end)

      r = Enum.map(rows, & &1.scaled)

      {:ok,
       %{
         rows: rows,
         r: r,
         j: Enum.map(rows, & &1.jacobian),
         merit: Matrix.dot(r, r) / 2,
         scenario: s,
         reports: result.trajectory.assumptions.maneuvers,
         forces: result.trajectory.assumptions.forces,
         propagation_us: us
       }}
    else
      false -> {:error, :goal_at_or_before_burn}
      {_, {:error, reason}} -> {:error, reason}
      error -> error
    end
  catch
    {:goal, reason} -> {:error, reason}
  end

  defp ordered(actual, template) do
    order = fn burns ->
      burns |> Enum.sort_by(& &1.epoch.seconds_since_j2000) |> Enum.map(& &1.id)
    end

    if order.(actual) == order.(template), do: :ok, else: {:error, :burn_order}
  end
end
