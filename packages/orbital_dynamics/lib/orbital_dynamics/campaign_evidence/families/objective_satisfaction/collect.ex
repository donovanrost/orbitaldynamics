defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.Collect do
  @moduledoc """
  Objective satisfaction reports (`objective_satisfaction_report.v1`).
  """

  alias Orbital.Lineage.Aggregate
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @met ["satisfied", "complete", "completed", "selected", "met"]
  @unmet ~w(unsatisfied not_satisfied not_met missing missed failed late overdue violated breached)
  @partial ~w(partial shortfall insufficient below_target below_threshold under_target
              under_threshold gap has_gap at_risk needs_replan needs_refresh requires_attention
              degraded behind_plan)
  @candidate_available ["candidate_found", "candidate_window_available", "viable_candidate"]
  @no_candidate_window ["no_candidate", "no_window", "no_viable_candidate"]

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["objective_satisfaction_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "objective_satisfaction_report.v1"]}]}],
        review: %{
          type: "objective_satisfaction_review",
          action: "review_objective_satisfaction",
          rows_key: "source_objective_satisfaction",
          embedded: ["source_objective_satisfaction"],
          defaults: [
            {"id", ["objective_id", "subject_id", "id"]},
            {"objective", ["objective", "objective_type"]},
            {"status", ["objective_status"]},
            {"target_id", ["target_id"]},
            {"ground_station_id", ["ground_station_id"]}
          ],
          row: &objective_row/1,
          report: %{
            fields: %{"schema_contract" => "objective_satisfaction_report.v1"},
            counts: [{"status_counts", "status", &status_value/1}]
          }
        }
      },
      planner: %{keys: keys, fallback: [hd(keys)]}
    }
  end

  defp objective_row(row), do: if(Map.get(row, "objective") not in [nil, ""], do: row)

  @doc "The status token of an objective status."
  def status_value(status) when is_boolean(status), do: if(status, do: "met", else: "unmet")
  def status_value(status), do: status |> Aggregate.token() |> status_token()

  defp status_token(status) when status in @met, do: "met"
  defp status_token(status) when status in @unmet, do: "unmet"
  defp status_token(status) when status in @partial, do: "partial"
  defp status_token(status) when status in @candidate_available, do: "candidate_available"
  defp status_token(status) when status in @no_candidate_window, do: "no_candidate_window"
  defp status_token(status), do: status
end
