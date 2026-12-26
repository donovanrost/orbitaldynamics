defmodule Orbital.Replanning.CampaignStrategySpec.SourceTimelineLifecycleState do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id

  field :approval_transition,
        nested(Orbital.Campaign.Planner.SpecFragments.ApprovalTransition)

  field :approval_transition_decision, enum(["none", "preserve_source", "record", "review"])
  field :import_action, :string
  field :invalid_activity_input, :boolean
  field :invalid_activity_input_count, :integer, min: 0
  field :invalid_activity_input_reasons, list_of(:string)
  field :operator_action_reasons, list_of(:string)

  field :planned_activity_context,
        nested(Orbital.Campaign.Planner.SpecFragments.ActivityContext)

  field :planned_activity_id, :stable_id
  field :planned_activity_ids, list_of(:stable_id)
  field :planned_executed, :boolean
  field :planned_locked, :boolean

  field :planned_protection_decision, :json_term,
    schema: %{
      "oneOf" => [
        %{
          "additionalProperties" => true,
          "properties" => %{
            "activity_id" => %{
              "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
              "type" => "string"
            },
            "approval_status" => %{"type" => "string"},
            "approved" => %{"type" => "boolean"},
            "invalid_activity_input" => %{"type" => "boolean"},
            "invalid_activity_input_reason" => %{"type" => "string"},
            "locked" => %{"type" => "boolean"},
            "protection_category" => %{"type" => "string"},
            "protection_decision" => %{"type" => "string"},
            "reason" => %{"type" => "string"},
            "status" => %{"type" => "string"},
            "timeline_id" => %{
              "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
              "type" => "string"
            },
            "timeline_identity" => %{
              "additionalProperties" => true,
              "properties" => %{
                "activity_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "activity_type" => %{"type" => "string"},
                "scenario_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "source_window_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "subject_id" => %{"type" => "string"},
                "timeline_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                }
              },
              "type" => "object"
            }
          },
          "type" => "object"
        },
        %{"type" => "string"}
      ]
    }

  field :realized_activity_context,
        nested(Orbital.Campaign.Planner.SpecFragments.ActivityContext)

  field :realized_activity_id, :stable_id
  field :realized_activity_ids, list_of(:stable_id)
  field :realized_executed, :boolean
  field :realized_locked, :boolean

  field :realized_protection_decision, :json_term,
    schema: %{
      "oneOf" => [
        %{
          "additionalProperties" => true,
          "properties" => %{
            "activity_id" => %{
              "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
              "type" => "string"
            },
            "approval_status" => %{"type" => "string"},
            "approved" => %{"type" => "boolean"},
            "invalid_activity_input" => %{"type" => "boolean"},
            "invalid_activity_input_reason" => %{"type" => "string"},
            "locked" => %{"type" => "boolean"},
            "protection_category" => %{"type" => "string"},
            "protection_decision" => %{"type" => "string"},
            "reason" => %{"type" => "string"},
            "status" => %{"type" => "string"},
            "timeline_id" => %{
              "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
              "type" => "string"
            },
            "timeline_identity" => %{
              "additionalProperties" => true,
              "properties" => %{
                "activity_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "activity_type" => %{"type" => "string"},
                "scenario_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "source_window_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                },
                "subject_id" => %{"type" => "string"},
                "timeline_id" => %{
                  "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                  "type" => "string"
                }
              },
              "type" => "object"
            }
          },
          "type" => "object"
        },
        %{"type" => "string"}
      ]
    }

  field :required_operator_action, :string
  field :required_operator_actions, list_of(:string)
  field :review_required, :boolean
  field :schema_contract, :string
  field :state_status, :string

  field :status_transition,
        nested(Orbital.Campaign.Planner.SpecFragments.ApprovalTransition)

  field :status_transition_decision, enum(["none", "preserve_source", "record", "review"])
  field :timeline_id, :stable_id
  field :timeline_identity_collision, :boolean
  field :transition_decision, enum(["none", "preserve_source", "record", "review"])
end
