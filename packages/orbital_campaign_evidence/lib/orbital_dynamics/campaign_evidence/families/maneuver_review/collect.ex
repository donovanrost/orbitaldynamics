defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Collect do
  @moduledoc """
  Maneuver review reports (`maneuver_review_report.v2`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  @row_defaults ~w(scenario_id maneuver_type maneuver_success maneuver_result
                   maneuver_success_factor maneuver_success_factor_source
                   execution_uncertainty_status execution_uncertainty timing_3sigma_s
                   delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s execution_uncertainty_source)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["maneuver_review_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "maneuver_review_report.v2"]}]}],
        build_order: :direct_first,
        review: %{
          type: "maneuver_review",
          action: "review_maneuver",
          rows_key: "source_maneuver_review",
          embedded: ["source_maneuver_review"],
          defaults:
            [{"maneuver_id", ["maneuver_id", "subject_id", "id"]}] ++
              Enum.map(@row_defaults, &{&1, [&1]}),
          row: &feedback_row/1,
          report: %{
            fields: %{
              "schema_contract" => "maneuver_review_report.v2",
              "model" => "preserved_maneuver_review_rows"
            },
            rows: {"rows", "maneuver_count"},
            counts: [{"required_operator_action_counts", "required_operator_action", :values}],
            extra: fn rows, _source ->
              %{
                "execution_uncertainty_declared_count" => count(rows, "declared"),
                "execution_uncertainty_missing_count" => count(rows, "missing")
              }
            end
          }
        }
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  defp feedback_row(row),
    do: if(OperationalFeedback.maneuver_review_feedback_key(row) not in [nil, ""], do: row)

  defp count(rows, status) do
    case Enum.count(rows, &(Map.get(&1, "execution_uncertainty_status") == status)) do
      0 -> nil
      count -> count
    end
  end
end
