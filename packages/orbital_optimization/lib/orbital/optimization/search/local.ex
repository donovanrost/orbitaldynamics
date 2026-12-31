defmodule Orbital.Optimization.Search.Local do
  @moduledoc """
  Deterministic, bounded local-neighborhood generation for numeric parameters.

  The generator emits the seed followed by one decrease and one increase for
  each stepped parameter. Parameter names, move order, bounds, and truncation
  are retained so callers can inspect exactly which alternatives were offered.
  """

  alias __MODULE__.{Input, Reference}
  alias Orbital.Optimization.Search.Native

  @default_max_alternatives Input.default_max_alternatives()
  @max_step_parameters Input.max_step_parameters()
  @max_alternatives_limit Input.max_alternatives_limit()

  @doc """
  Declares the neighborhood model, deterministic ordering, and known limits.
  """
  def capabilities do
    %{
      generator: :numeric_parameter_local_neighborhood,
      model: :deterministic_bounded_single_axis_step,
      validation_level: :input_validated,
      output: :inspectable_parameter_alternatives,
      ordering: :seed_then_parameter_ascending_then_decrease_increase,
      random?: false,
      default_max_alternatives: @default_max_alternatives,
      max_step_parameters: @max_step_parameters,
      max_alternatives_limit: @max_alternatives_limit,
      known_limits: [
        :numeric_scalar_parameters_only,
        :single_axis_single_step_moves_only,
        :box_bounds_only,
        :one_neighborhood_generation,
        :no_constraint_evaluation,
        :no_solver
      ]
    }
  end

  @doc """
  Generates a bounded axis-step neighborhood around `seed_parameters`.

  Required option `:steps` is a non-empty map whose keys identify seed
  parameters and whose values are positive numeric step sizes. Optional
  `:bounds` entries use `{minimum, maximum}` tuples. The returned alternative
  order is always seed first, then parameter-name ascending, with decrease
  before increase. `:max_alternatives` includes the seed and defaults to
  #{@default_max_alternatives}; the hard maximum is #{@max_alternatives_limit}.
  At most #{@max_step_parameters} parameters may have steps.
  """
  def neighborhood(seed_parameters, opts) do
    {parameters, steps, bounds, _, limit} = input = Input.normalize!(seed_parameters, opts)

    axes =
      for {name, step} <- steps,
          do: {name, Map.fetch!(parameters, name), step, Map.get(bounds, name)}

    case Native.neighborhood(axes, limit) do
      :scalar -> Reference.generate(input)
      :overflow -> raise ArithmeticError
      result -> describe(input, result)
    end
  end

  defp describe({parameters, steps, bounds, prefix, limit}, {names, attempts, count, truncated}) do
    axes = List.to_tuple(names)
    seed_id = "#{prefix}:seed"

    seed = %{
      "id" => seed_id,
      "generation_index" => 0,
      "parameters" => parameters,
      "move" => %{"type" => "seed"}
    }

    {accepted, rejected} =
      Enum.reduce(attempts, {[seed], []}, fn {index, axis, direction, delta, to, outcome},
                                             {accepted, rejected} ->
        name = elem(axes, axis)

        move = %{
          "type" => "axis_step",
          "parameter" => name,
          "direction" => Atom.to_string(direction),
          "delta" => delta,
          "from" => Map.fetch!(parameters, name),
          "to" => to
        }

        row = %{
          "id" => "#{prefix}:#{name}:#{direction}",
          "generation_index" => index,
          "move" => move
        }

        case outcome do
          :offered ->
            {[Map.put(row, "parameters", Map.put(parameters, name, to)) | accepted], rejected}

          reason ->
            {accepted, [Map.put(row, "reason", Atom.to_string(reason)) | rejected]}
        end
      end)

    %{
      "model" => "deterministic_bounded_single_axis_step",
      "seed_id" => seed_id,
      "seed_parameters" => parameters,
      "step_parameters" => names,
      "steps" => steps,
      "bounds" =>
        Map.new(bounds, fn {name, {lo, hi}} -> {name, %{"minimum" => lo, "maximum" => hi}} end),
      "ordering" => "seed_then_parameter_ascending_then_decrease_increase",
      "max_alternatives" => limit,
      "generated_move_count" => length(attempts),
      "feasible_move_count" => count - 1 + truncated,
      "alternative_count" => count,
      "rejected_move_count" => length(rejected),
      "truncated_move_count" => truncated,
      "alternatives" => Enum.reverse(accepted),
      "rejected_moves" => Enum.reverse(rejected)
    }
  end
end
