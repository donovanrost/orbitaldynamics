defmodule Orbital.Assurance.ModelValidation.ResultSetRecords do
  @moduledoc false

  alias Orbital.Assurance.ModelValidation.Scope

  def build(result, {registry, propagator_ids, output_ids, projectors}) do
    result.assumptions
    |> validation_ids(propagator_ids, output_ids)
    |> Enum.uniq()
    |> Enum.map(fn id ->
      base = Map.fetch!(registry, id)

      case Map.fetch(projectors, id) do
        :error -> %{record: base, decisions: []}
        {:ok, {claim, provider}} -> select(result, base, claim, provider)
      end
    end)
  end

  defp select(%{errors: [], trajectory_results: [_ | _] = rows}, base, claim, provider)
       when is_list(rows) do
    decisions =
      Enum.map(rows, fn
        %{status: status} when status != :ok ->
          {:outside, [:failed_trajectory]}

        %{trajectory: trajectory} ->
          case provider.validation_parameters(base["id"], trajectory) do
            {:ok, params} -> Scope.coverage(claim, params)
            {:error, reason} -> {:outside, [reason]}
          end

        _ ->
          {:outside, [:missing_trajectory]}
      end)

    record = if Enum.all?(decisions, &match?({:covered, _}, &1)), do: claim, else: base
    %{record: record, decisions: decisions}
  end

  defp select(_, base, _, _),
    do: %{record: base, decisions: [{:outside, [:incomplete_result_set]}]}

  defp validation_ids(assumptions, propagator_ids, output_ids) do
    []
    |> maybe_add_propagator(
      Map.get(assumptions, :propagator) || Map.get(assumptions, "propagator"),
      propagator_ids
    )
    |> add_outputs(
      Map.get(assumptions, :outputs) || Map.get(assumptions, "outputs") || [],
      output_ids
    )
  end

  defp maybe_add_propagator(ids, propagator, propagator_ids) do
    case Map.fetch(propagator_ids, propagator) do
      {:ok, id} -> [id | ids]
      :error -> ids
    end
  end

  defp add_outputs(ids, outputs, output_ids) when is_list(outputs) do
    output_ids =
      outputs
      |> Enum.map(&Map.get(output_ids, &1))
      |> Enum.reject(&is_nil/1)

    ids ++ output_ids
  end

  defp add_outputs(ids, _outputs, _output_ids), do: ids
end
