defmodule OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Collect do
  @moduledoc """
  Contact filter reports (`contact_filter_report.v1`): the suppressed candidates.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["contact_filter_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [{:list, ["suppressed_candidates"]}, {:contract, [nil, "contact_filter_report.v1"]}]}
           ]}
        ],
        review: %{
          type: "contact_suppression",
          action: "review_contact_suppression",
          rows_key: "source_contact_suppression",
          embedded: ["source_contact_suppression"],
          defaults: [
            {"id", ["activity_id", "subject_id", "id"]},
            {"ground_station_id", ["ground_station_id"]},
            {"suppressed_reason", ["suppressed_reason", "reason"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "contact_filter_report.v1",
              "model" => "preserved_contact_suppression_rows"
            },
            rows: {"suppressed_candidates", "suppressed_candidate_count"},
            counts: [{"suppressed_reason_counts", "suppressed_reason"}],
            extra: &invalid_inputs/2
          }
        }
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  defp invalid_inputs(rows, _source) do
    invalid = Enum.filter(rows, &invalid_input_row?/1)

    %{
      "invalid_contact_input_count" => length(invalid),
      "invalid_contact_input_ids" => Enum.map(invalid, & &1["id"])
    }
  end

  defp invalid_input_row?(row) do
    row["invalid_contact_input"] == true or
      row["suppressed_reason"] == "invalid_contact_input" or
      row["required_operator_action"] == "review_invalid_contact_filter_input" or
      row["action"] == "review_invalid_contact_filter_input"
  end
end
