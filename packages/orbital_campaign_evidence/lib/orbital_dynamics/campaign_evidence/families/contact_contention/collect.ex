defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContention.Collect do
  @moduledoc """
  Contact contention reports (`contact_contention_report.v2`), including the one a result
  artifact's contact allocation report nests.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["contact_contention_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields:
          [:artifact | keys] ++ [["contact_allocation_report", "contact_contention_report"]],
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ["conflict_groups", "invalid_contact_inputs"]},
                {:contract, [nil, "contact_contention_report.v2"]}
              ]}
           ]}
        ],
        review: %{
          type: "contact_contention_review",
          action: "review_contact_contention",
          rows_key: "source_contact_contention",
          embedded: ["source_contention_group", "source_invalid_contact_input"],
          defaults: [
            {"id", ["subject_id", "contact_id"]},
            {"contact_id", ["contact_id", "subject_id"]},
            {"required_operator_action", ["required_operator_action"]},
            {"approval_status", ["approval_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "contact_contention_report.v2",
              "model" => "preserved_contact_contention_review_rows"
            },
            rows: nil,
            extra: &split_rows/2
          }
        }
      },
      planner: %{keys: keys}
    }
  end

  defp split_rows(rows, _source) do
    {invalid, groups} = Enum.split_with(rows, &invalid_input_row?/1)

    %{
      "conflict_groups" => groups,
      "conflict_group_count" => length(groups),
      "invalid_contact_inputs" => invalid,
      "invalid_contact_input_count" => length(invalid),
      "invalid_contact_input_ids" =>
        Enum.map(invalid, &contact_id(&1["contact_id"] || &1["id"] || &1["subject_id"]))
    }
  end

  defp invalid_input_row?(row),
    do:
      row["invalid_contact_input"] == true or row["invalid_contact_input_reason"] not in [nil, ""]

  defp contact_id(value) when is_binary(value), do: if(value == "", do: nil, else: value)
  defp contact_id(value) when is_atom(value) and not is_nil(value), do: Atom.to_string(value)
  defp contact_id(value) when is_integer(value), do: Integer.to_string(value)
  defp contact_id(_value), do: nil
end
