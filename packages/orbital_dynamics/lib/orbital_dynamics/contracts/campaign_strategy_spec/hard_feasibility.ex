defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.HardFeasibility do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :schema_contract, :string, required: true, const: "candidate_feasibility.v1"
  field :mode, :string, required: true, const: "hard"
  field :alternative_id, :stable_id, required: true
  field :parameter_revision, :stable_id, required: true, nullable: true

  field :parameter_content_identity, :json_term,
    required: true,
    schema: %{
      "oneOf" => [
        %{"type" => "null"},
        %{
          "additionalProperties" => false,
          "properties" => %{
            "algorithm" => %{
              "const" => "erlang_term_to_binary_deterministic_sha256.v1",
              "type" => "string"
            },
            "sha256" => %{"pattern" => "^[0-9a-f]{64}$", "type" => "string"}
          },
          "required" => ["algorithm", "sha256"],
          "type" => "object"
        }
      ]
    }

  field :source_evidence_registry_id, :stable_id, required: true
  field :spacecraft_id, :stable_id, required: true, nullable: true
  field :status, enum(["feasible", "infeasible"]), required: true
  field :eligible, :boolean, required: true

  field :evidence_bindings, :object, required: true, closed: true do
    field :resource_state_trace, :json_term,
      required: true,
      schema: %{
        "oneOf" => [
          %{"type" => "null"},
          %{
            "additionalProperties" => false,
            "properties" => %{
              "expected_id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              },
              "id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              },
              "revision" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              }
            },
            "required" => ["id", "expected_id"],
            "type" => "object"
          }
        ]
      }

    field :downlink_link_budget, :json_term,
      required: true,
      schema: %{
        "oneOf" => [
          %{"type" => "null"},
          %{
            "additionalProperties" => false,
            "properties" => %{
              "expected_id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              },
              "id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              },
              "revision" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => ["string", "null"]
              }
            },
            "required" => ["id", "expected_id"],
            "type" => "object"
          }
        ]
      }
  end

  field :threshold_evaluations,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ThresholdEvaluations)
        ),
        required: true

  field :blocker_reasons, list_of(:string), required: true

  field :blockers, list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Blockers)),
    required: true

  field :model_limits,
        list_of(
          enum([
            "caller_supplied_candidate_evidence_only",
            "caller_supplied_trusted_composition_registry_not_authentication",
            "no_registry_signature_or_authentication",
            "coordinated_registry_and_artifact_replacement_out_of_scope",
            "one_resource_state_trace_per_candidate",
            "one_downlink_link_budget_per_candidate",
            "registry_routes_candidate_parameters_to_exact_source_artifact_ids",
            "one_resource_state_threshold_per_candidate",
            "one_downlink_threshold_per_candidate",
            "resource_threshold_uses_semantically_validated_trace_states",
            "downlink_completion_uses_supported_volume_and_declared_required_volume",
            "no_cross_candidate_resource_allocation",
            "no_operational_calibration_or_network_truth",
            "no_schedule_mutation_or_post_ranking_repair",
            "no_solver_execution"
          ])
        ),
        required: true
end
