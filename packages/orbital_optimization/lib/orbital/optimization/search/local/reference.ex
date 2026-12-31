defmodule Orbital.Optimization.Search.Local.Reference do
  @moduledoc false
  alias Orbital.Optimization.Search.Local.Input

  # Scalar replay for artifact checks and exceptional ground inputs.
  def neighborhood(seed, opts), do: generate(Input.normalize!(seed, opts))

  def generate({parameters, steps, bounds, id_prefix, max_alternatives}) do
    step_parameter_names = steps |> Map.keys() |> Enum.sort()

    move_attempts =
      step_parameter_names
      |> Enum.flat_map(fn parameter ->
        step = Map.fetch!(steps, parameter)

        [
          move_attempt(parameters, bounds, id_prefix, parameter, -step, "decrease"),
          move_attempt(parameters, bounds, id_prefix, parameter, step, "increase")
        ]
      end)
      |> Enum.with_index(1)
      |> Enum.map(fn {attempt, generation_index} ->
        put_in(attempt, ["alternative", "generation_index"], generation_index)
      end)

    {feasible_attempts, bound_rejections} =
      Enum.split_with(move_attempts, &is_nil(&1["rejection_reason"]))

    selected_attempts = Enum.take(feasible_attempts, max_alternatives - 1)
    truncated_attempts = Enum.drop(feasible_attempts, max_alternatives - 1)

    seed_id = "#{id_prefix}:seed"

    seed = %{
      "id" => seed_id,
      "generation_index" => 0,
      "parameters" => parameters,
      "move" => %{"type" => "seed"}
    }

    alternatives =
      [seed | Enum.map(selected_attempts, & &1["alternative"])]

    rejected_moves =
      (Enum.map(bound_rejections, &rejected_move/1) ++
         Enum.map(truncated_attempts, &rejected_move(&1, "alternative_limit")))
      |> Enum.sort_by(&{&1["generation_index"], &1["id"]})

    %{
      "model" => "deterministic_bounded_single_axis_step",
      "seed_id" => seed_id,
      "seed_parameters" => parameters,
      "step_parameters" => step_parameter_names,
      "steps" => steps,
      "bounds" => json_bounds(bounds),
      "ordering" => "seed_then_parameter_ascending_then_decrease_increase",
      "max_alternatives" => max_alternatives,
      "generated_move_count" => length(move_attempts),
      "feasible_move_count" => length(feasible_attempts),
      "alternative_count" => length(alternatives),
      "rejected_move_count" => length(rejected_moves),
      "truncated_move_count" => length(truncated_attempts),
      "alternatives" => alternatives,
      "rejected_moves" => rejected_moves
    }
  end

  defp move_attempt(parameters, bounds, id_prefix, parameter, delta, direction) do
    from = Map.fetch!(parameters, parameter)
    to = from + delta

    alternative = %{
      "id" => "#{id_prefix}:#{parameter}:#{direction}",
      "parameters" => Map.put(parameters, parameter, to),
      "move" => %{
        "type" => "axis_step",
        "parameter" => parameter,
        "direction" => direction,
        "delta" => delta,
        "from" => from,
        "to" => to
      }
    }

    %{
      "alternative" => alternative,
      "rejection_reason" => bound_rejection_reason(parameter, to, bounds)
    }
  end

  defp bound_rejection_reason(parameter, value, bounds) do
    case Map.get(bounds, parameter) do
      {minimum, _maximum} when value < minimum -> "below_minimum_bound"
      {_minimum, maximum} when value > maximum -> "above_maximum_bound"
      _bound -> nil
    end
  end

  defp rejected_move(attempt, reason \\ nil) do
    alternative = attempt["alternative"]

    %{
      "id" => alternative["id"],
      "generation_index" => alternative["generation_index"],
      "move" => alternative["move"],
      "reason" => reason || attempt["rejection_reason"]
    }
  end

  defp json_bounds(bounds) do
    Map.new(bounds, fn {parameter, {minimum, maximum}} ->
      {parameter, %{"minimum" => minimum, "maximum" => maximum}}
    end)
  end
end
