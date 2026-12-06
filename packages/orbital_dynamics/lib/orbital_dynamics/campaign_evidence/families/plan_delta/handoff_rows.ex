defmodule OrbitalDynamics.CampaignEvidence.Families.PlanDelta.HandoffRows do
  @moduledoc "The scheduler handoff manifest row of a plan delta review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.Communications.ProviderResult

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header(nil, nil, nil, except: ["source_review_row"]) ++
          [
            {"id", {:text, ["scheduler_handoff:", {:first, ["id", {:env, :rank}]}]}},
            {"import_action", {:fun, &import_action/1}},
            {"import_side", {:bound, :import_side}},
            {"scheduler_handoff_type", {:env_fun, &sided(&1, &2, "scheduler_handoff_type")}},
            {"scheduler_handoff_id", {:env_fun, &sided(&1, &2, "scheduler_handoff_id")}},
            {"scheduler_handoff_contract",
             {:env_fun, &sided(&1, &2, "scheduler_handoff_contract")}},
            {"has_scheduler_handoff", {:env_fun, &sided(&1, &2, "has_scheduler_handoff")}},
            {"import_activity_context",
             {:map, &ProviderResult.normalize_artifact_fields/1,
              {:env_fun, &sided(&1, &2, "activity_context")}}},
            {"import_status",
             {:call, :adapter_import_status,
              [
                {:bound, :import_status},
                {:default, "approval_status", "operator_review_required"}
              ]}},
            {"scheduler_handoff_status", {:bound, :import_status}}
          ],
      passthrough: ~w(
        subject_id activity_id activity_type target_id repair_action
        required_operator_action source_timeline_id replacement_activity_id
        replacement_timeline_id timeline_link source_timeline_identity
        replacement_timeline_identity source_scheduler_handoff_status
        replacement_scheduler_handoff_status invalid_scheduler_handoff
        invalid_scheduler_handoff_reason source_scheduler_handoff source_delta
      ),
      bind: &bind/1
    }
  end

  defp bind(row) do
    side = import_side(row)

    %{
      import_side: side,
      import_status: Map.get(row, "#{side}_scheduler_handoff_status", "not_applicable")
    }
  end

  defp import_side(%{"replacement_activity_id" => replacement_id} = row)
       when is_binary(replacement_id) and replacement_id != "" do
    if Map.has_key?(row, "replacement_scheduler_handoff_status"),
      do: "replacement",
      else: "source"
  end

  defp import_side(_row), do: "source"

  defp import_action(%{"repair_action" => action}) when action in ["moved", "replaced"],
    do: "import_replacement_activity"

  defp import_action(%{"repair_action" => "canceled"}), do: "cancel_source_activity"
  defp import_action(%{"repair_action" => "suppressed"}), do: "suppress_source_activity"

  defp import_action(%{"repair_action" => "preserved_executed"}),
    do: "record_preserved_executed_activity"

  defp import_action(%{"repair_action" => "preserved"}), do: "record_preserved_activity"
  defp import_action(_row), do: "review_plan_delta"

  defp sided(row, env, suffix), do: row["#{env.bound.import_side}_#{suffix}"]
end
