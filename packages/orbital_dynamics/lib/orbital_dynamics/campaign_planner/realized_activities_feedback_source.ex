defmodule OrbitalDynamics.CampaignPlanner.RealizedActivitiesFeedbackSource do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries

  alias OrbitalDynamics.CampaignEvidence.Feedback.Validation

  alias OrbitalDynamics.CampaignPlanner.{
    OperationalFeedbackSourceMetadata,
    PriorActivityContext,
    RealizedFeedbackTrustBoundaries,
    RealizedFeedbackWeights,
    ValueEncoding
  }

  def source(realized_activities, feedback, prior_plan),
    do: source(realized_activities, feedback, prior_plan, callbacks())

  def source(realized_activities, feedback, prior_plan, callbacks)
      when is_list(realized_activities) do
    if realized_activities == [] do
      nil
    else
      stringify_keys = Keyword.fetch!(callbacks, :stringify_keys)

      invalid_realized_activity_feedback_input? =
        Keyword.fetch!(callbacks, :invalid_realized_activity_feedback_input?)

      enrich_realized_activities_with_planned_context =
        Keyword.fetch!(callbacks, :enrich_realized_activities_with_planned_context)

      operational_feedback_data_keys = Keyword.fetch!(callbacks, :operational_feedback_data_keys)

      invalid_realized_activity_feedback_sections =
        Keyword.fetch!(callbacks, :invalid_realized_activity_feedback_sections)

      activity_trust_boundaries = Keyword.fetch!(callbacks, :activity_trust_boundaries)
      feedback_trust_boundaries = Keyword.fetch!(callbacks, :feedback_trust_boundaries)
      weighted_feedback_row_count = Keyword.fetch!(callbacks, :weighted_feedback_row_count)
      feedback_weight_sources = Keyword.fetch!(callbacks, :feedback_weight_sources)
      put_invalid_sections = Keyword.fetch!(callbacks, :put_invalid_sections)
      compact_map = Keyword.fetch!(callbacks, :compact_map)

      realized_activities = Enum.map(realized_activities, stringify_keys)

      feedback_realized_activities =
        Enum.reject(realized_activities, invalid_realized_activity_feedback_input?)

      enriched_realized_activities =
        enrich_realized_activities_with_planned_context.(feedback_realized_activities, prior_plan)

      input_keys = operational_feedback_data_keys.(feedback)
      invalid_sections = invalid_realized_activity_feedback_sections.(realized_activities)

      trust_boundaries =
        realized_activities
        |> Enum.flat_map(activity_trust_boundaries)
        |> Enum.uniq()
        |> Enum.sort()

      feedback_trust_boundaries = feedback_trust_boundaries.(enriched_realized_activities)
      weighted_feedback_row_count = weighted_feedback_row_count.(realized_activities)
      feedback_weight_sources = feedback_weight_sources.(realized_activities)

      %{
        "source" => "mission_state.realized_activities",
        "input_keys" => input_keys,
        "realized_activity_count" => length(realized_activities),
        "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
        "trust_boundaries" => trust_boundaries,
        "feedback_trust_boundaries" =>
          if(feedback_trust_boundaries == %{}, do: nil, else: feedback_trust_boundaries),
        "weighted_feedback_row_count" =>
          if(weighted_feedback_row_count > 0, do: weighted_feedback_row_count),
        "feedback_weight_sources" =>
          if(feedback_weight_sources == [], do: nil, else: feedback_weight_sources)
      }
      |> put_invalid_sections.(invalid_sections)
      |> compact_map.()
    end
  end

  def source(_realized_activities, _feedback, _prior_plan, _callbacks), do: nil

  defp callbacks do
    [
      stringify_keys: &ValueEncoding.stringify_keys/1,
      invalid_realized_activity_feedback_input?: &Validation.invalid_realized_input?/1,
      enrich_realized_activities_with_planned_context: &PriorActivityContext.enrich/2,
      operational_feedback_data_keys: &OperationalFeedbackSourceMetadata.data_keys/1,
      invalid_realized_activity_feedback_sections: &Validation.realized_sections(&1, :planner),
      activity_trust_boundaries: &TrustBoundaries.activity_boundaries/1,
      feedback_trust_boundaries: &RealizedFeedbackTrustBoundaries.feedback_boundaries/1,
      weighted_feedback_row_count: &RealizedFeedbackWeights.weighted_row_count/1,
      feedback_weight_sources: &RealizedFeedbackWeights.sources/1,
      put_invalid_sections: &put_invalid_sections/2,
      compact_map: &ValueEncoding.compact_map/1
    ]
  end

  defp put_invalid_sections(source, []), do: source

  defp put_invalid_sections(source, invalid_sections) do
    OperationalFeedbackSourceMetadata.put_invalid_sections(source, invalid_sections)
  end
end
