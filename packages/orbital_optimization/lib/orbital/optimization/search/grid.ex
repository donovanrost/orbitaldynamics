defmodule Orbital.Optimization.Search.Grid do
  @moduledoc """
  Deterministic grid expansion for simple maneuver trade studies.
  """

  alias __MODULE__.{Candidate, Reference}
  alias Orbital.Optimization.Search.Native
  alias Orbital.Artifact.StableIdValidation
  alias Orbital.{Astro.Scenario, Foundation.Vector3}

  @doc """
  Declares the generator model, ordering policy, and known limits.
  """
  def capabilities do
    %{
      generator: :impulsive_burn_grid,
      model: :deterministic_cartesian_delta_v_grid,
      validation_level: :assumption_declared,
      output: :scenario_candidates,
      ordering: :input_order_cartesian_product,
      random?: false,
      known_limits: [
        :impulsive_burn_only,
        :no_optimizer,
        :no_constraint_pruning,
        :no_frame_transformation
      ]
    }
  end

  @doc """
  Expands one base scenario across burn epochs and delta-v vectors.
  """
  def impulsive_burn_grid(%Scenario{} = base_scenario, opts) when is_list(opts) do
    burn_epoch_s_values = Keyword.fetch!(opts, :burn_epoch_s)
    delta_v_km_s_values = Keyword.fetch!(opts, :delta_v_km_s)
    id_prefix = Keyword.get(opts, :id_prefix, "#{base_scenario.id}_grid")

    validate!(burn_epoch_s_values, delta_v_km_s_values, id_prefix)

    epochs = length(burn_epoch_s_values)
    deltas = length(delta_v_km_s_values)

    if tuple_axes?(epochs, deltas) do
      expand(
        base_scenario,
        id_prefix,
        List.to_tuple(burn_epoch_s_values),
        List.to_tuple(delta_v_km_s_values),
        0,
        []
      )
    else
      Reference.generate(base_scenario, burn_epoch_s_values, delta_v_km_s_values, id_prefix)
    end
  end

  # BEAM tuples have a 24-bit arity. Larger lists remain valid inputs.
  @doc false
  def tuple_axes?(epochs, deltas), do: epochs <= 16_777_215 and deltas <= 16_777_215

  defp expand(base, prefix, epochs, deltas, consumed, acc) do
    page = Native.grid(tuple_size(epochs), tuple_size(deltas), consumed)

    {next, acc} =
      Enum.reduce(page, {consumed, acc}, fn {ordinal, i, j}, {previous, acc}
                                            when ordinal == previous + 1 ->
        scenario =
          Candidate.scenario(base, prefix, i, j, elem(epochs, i - 1), elem(deltas, j - 1))

        {ordinal, [scenario | acc]}
      end)

    if next == tuple_size(epochs) * tuple_size(deltas) do
      Enum.reverse(acc)
    else
      expand(base, prefix, epochs, deltas, next, acc)
    end
  end

  defp validate!(burn_epoch_s_values, delta_v_km_s_values, id_prefix) do
    cond do
      not non_empty_numbers?(burn_epoch_s_values) ->
        raise ArgumentError, "burn_epoch_s must be a non-empty list of numeric seconds"

      not non_empty_vectors?(delta_v_km_s_values) ->
        raise ArgumentError, "delta_v_km_s must be a non-empty list of numeric {x, y, z} vectors"

      not StableIdValidation.valid?(id_prefix) ->
        raise ArgumentError, "id_prefix must be a valid stable ID"

      true ->
        :ok
    end
  end

  defp non_empty_numbers?(values) when is_list(values) and values != [] do
    Enum.all?(values, &(is_integer(&1) or is_float(&1)))
  end

  defp non_empty_numbers?(_values), do: false

  defp non_empty_vectors?(values) when is_list(values) and values != [] do
    Enum.all?(values, &Vector3.valid?/1)
  end

  defp non_empty_vectors?(_values), do: false
end
