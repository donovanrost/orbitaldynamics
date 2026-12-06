defmodule OrbitalDynamics.CampaignEvidence.Families.GenericReview.HandoffRows do
  @moduledoc """
  The scheduler handoff manifest row of a review row no family builds (`:generic`): the shared
  fields plus the passthrough fields every review row may carry.
  """

  alias OrbitalDynamics.HandoffManifest.GenericReviewPassthroughFields
  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    default = {:default, "scheduler_handoff_status", "present"}

    %{
      computed:
        HandoffRows.header(nil, nil, "present") ++
          [
            {"id",
             {:text,
              [
                "scheduler_handoff:",
                {:first, ["review_type", {:const, "review"}]},
                ":",
                {:first, ["id", {:env, :rank}]}
              ]}},
            {"import_action", {:call, :generic_review_import_action, ["review_type"]}},
            {"has_scheduler_handoff", {:call, :scheduler_handoff_present, [:row, default]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:call, :generic_review_activity_context, [:row]}]}}
          ],
      passthrough: ~w(
        source subject_id required_operator_action timeline_identity
        source_timeline_identity replacement_timeline_identity timeline_link
      ),
      merge: [
        {:merge_fun,
         fn row ->
           row
           |> Map.take(GenericReviewPassthroughFields.fields())
           |> Map.delete("has_scheduler_handoff")
         end}
      ]
    }
  end
end
