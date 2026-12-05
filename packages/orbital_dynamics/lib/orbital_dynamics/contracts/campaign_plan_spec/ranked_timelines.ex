defmodule OrbitalDynamics.Contracts.CampaignPlanSpec.RankedTimelines do
  @moduledoc false

  use OrbitalDynamics.Artifact.Spec, fragment: true

  field :scenario_id, :stable_id, required: true
  field :score, :number, required: true

  field :score_terms, :json_term,
    required: true,
    schema: %{
      "additionalProperties" => %{"type" => "number"},
      "properties" => %{
        "activity_count_penalty" => %{"type" => "number"},
        "activity_score" => %{"type" => "number"},
        "contact_value" => %{"type" => "number"},
        "eclipse_penalty" => %{"type" => "number"},
        "selected_contact_count" => %{"minimum" => 0, "type" => "integer"},
        "selected_observation_count" => %{"minimum" => 0, "type" => "integer"},
        "target_value" => %{"type" => "number"}
      },
      "required" => [
        "activity_score",
        "activity_count_penalty",
        "selected_observation_count",
        "selected_contact_count",
        "target_value",
        "contact_value",
        "eclipse_penalty"
      ],
      "type" => "object"
    }

  field :activity_count, :integer, required: true

  field :activities, list_of(nested(OrbitalDynamics.Contracts.CampaignPlanSpec.Activities)),
    required: true
end
