defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Summary do
  @moduledoc """
  The summary declaration of the `schema_validation_report.v1` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`).
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "schema_validation_report.v1"},
        trust: :report,
        counts: false
      },
      steps: [
        {:put, "row_count", &length/1},
        {:fields,
         [
           {"status_counts", :count_maps, {:token, "status"}},
           {"validated_contract_counts", :count_maps, {:token, "validated_contract"}},
           {"validation_mode_counts", :count_maps, {:token, "validation_mode"}},
           {"error_count", :sum_count, &count_or_length(&1, "error_count", "errors")},
           {"warning_count", :sum_count, &count_or_length(&1, "warning_count", "warnings")},
           {"remediation_count", :sum_count,
            &count_or_length(&1, "remediation_count", "remediation")}
         ] ++ for(field <- ~w(action category path), do: remediation_counts(field))}
      ]
    }
  end

  # A report's recorded count, or the length of the list it records when it has none.
  defp count_or_length(report, count_field, list_field) do
    case Encoding.numeric_or_nil(report[count_field]) do
      nil -> length(Map.get(report, list_field, []))
      count -> Aggregate.count(count)
    end
  end

  defp remediation_counts(field) do
    {"remediation_#{field}_counts", :count_maps,
     fn report ->
       report
       |> Map.get("remediation", [])
       |> Enum.map(&Map.get(&1, field))
       |> Aggregate.token_frequencies()
     end}
  end
end
