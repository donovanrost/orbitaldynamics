defmodule Orbital.ReplanningEvidence.RealizedActivitiesFeedbackSource do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries

  alias Orbital.CampaignEvidence.Feedback.Validation

  alias Orbital.{
    ReplanningEvidence.OperationalFeedbackSourceMetadata,
    CampaignEvidence.PriorActivityContext,
    ReplanningEvidence.RealizedFeedbackTrustBoundaries,
    ReplanningEvidence.RealizedFeedbackWeights
  }

  def source(realized_activities, feedback, prior_plan)
      when is_list(realized_activities) do
    if realized_activities == [] do
      nil
    else
      realized_activities = Enum.map(realized_activities, &Encoding.stringify_keys/1)

      feedback_realized_activities =
        Enum.reject(realized_activities, &Validation.invalid_realized_input?/1)

      enriched_realized_activities =
        PriorActivityContext.enrich(feedback_realized_activities, prior_plan)

      input_keys = OperationalFeedbackSourceMetadata.data_keys(feedback)
      invalid_sections = Validation.realized_sections(realized_activities, :planner)

      trust_boundaries =
        realized_activities
        |> Enum.flat_map(&TrustBoundaries.activity_boundaries/1)
        |> Enum.uniq()
        |> Enum.sort()

      feedback_trust_boundaries =
        RealizedFeedbackTrustBoundaries.feedback_boundaries(enriched_realized_activities)

      weighted_feedback_row_count =
        RealizedFeedbackWeights.weighted_row_count(realized_activities)

      feedback_weight_sources = RealizedFeedbackWeights.sources(realized_activities)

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
      |> put_invalid_sections(invalid_sections)
      |> Encoding.compact_map()
    end
  end

  def source(_realized_activities, _feedback, _prior_plan), do: nil

  defp put_invalid_sections(source, []), do: source

  defp put_invalid_sections(source, invalid_sections) do
    OperationalFeedbackSourceMetadata.put_invalid_sections(source, invalid_sections)
  end
end
