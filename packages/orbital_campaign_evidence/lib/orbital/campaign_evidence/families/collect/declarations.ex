defmodule Orbital.CampaignEvidence.Families.Collect.Declarations do
  @moduledoc """
  The collect declarations of the families that need nothing but a declaration (see
  `Orbital.CampaignEvidence.Families.Collect` for the format and the registry). Families with
  helper functions of their own keep a `Families.<Family>.Collect` module.
  """

  alias Orbital.CampaignEvidence.Common.SourceObjectives.Constraint, as: ConstraintObjectives
  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of `family`."
  @spec declaration(atom()) :: map()
  # candidate_diff: Candidate diff reports (`candidate_diff_report.v1`).
  def declaration(:candidate_diff) do
    keys = Collect.keys(["candidate_diff_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ~w(retained_candidates new_candidates invalidated_candidates)},
                {:contract, [nil, "candidate_diff_report.v1"]}
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major, fallback: [hd(keys)]}
    }
  end

  # candidate_rejection: Candidate rejection reports (`candidate_rejection_report.v2`).
  def declaration(:candidate_rejection) do
    keys = Collect.keys(["candidate_rejection_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "candidate_rejection_report.v2"]}]}]
      },
      planner: %{keys: keys, order: :key_major, fallback: [hd(keys)]}
    }
  end

  # constraint: Constraint reports (`constraint_report.v1`).
  def declaration(:constraint) do
    keys = Collect.keys(["constraint_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "constraint_report.v1"]}]}],
        review: %{
          type: "constraint_review",
          action: "review_constraint",
          rows_key: "source_constraint_row",
          embedded: ["source_constraint_row"],
          defaults: [
            {"constraint_id", ["constraint_id", "subject_id", "id"]},
            {"status", ["constraint_status", "status"]},
            {"metric", ["metric"]},
            {"value", ["value"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "constraint_report.v1",
              "model" => "preserved_constraint_rows"
            },
            counts: [{"status_counts", "status", &ConstraintObjectives.status_value/1}]
          }
        }
      },
      planner: %{keys: keys, fallback: [hd(keys)]}
    }
  end

  # contact_allocation: Contact allocation reports (`contact_allocation_report.v2`) and their summaries.
  def declaration(:contact_allocation) do
    summary_pairs = [
      {"source_contact_allocation_summary", "contact_allocation_summary"},
      {"source_contact_allocation_station_pressure_summary",
       "contact_allocation_station_pressure_summary"},
      {"source_contact_allocation_reservation_conflict_summary",
       "contact_allocation_reservation_conflict_summary"},
      {"source_contact_allocation_capacity_pack_summary",
       "contact_allocation_capacity_pack_summary"},
      {"source_contact_allocation_provider_reservation_request_summary",
       "contact_allocation_provider_reservation_request_summary"}
    ]

    refresh_keys =
      Enum.flat_map(
        ~w(
      contact_allocation_report contact_allocation_summary
      contact_allocation_station_pressure_summary
      contact_allocation_reservation_conflict_summary
      contact_allocation_capacity_pack_summary
      contact_allocation_provider_reservation_request_summary
    ),
        &["source_" <> &1, &1]
      )

    %{
      refresh: %{
        direct: refresh_keys,
        artifact_fields: [:artifact | refresh_keys],
        rules: [
          {:report, [{:rows, [nil, "contact_allocation_report.v2"]}]},
          {:fun,
           &Orbital.CampaignEvidence.Families.ContactAllocation.Summary.report_from_summary_artifact/1}
        ],
        review: %{
          type: "contact_allocation_review",
          action: "review_contact_allocation",
          rows_key: "source_contact_allocation",
          embedded: ["source_contact_allocation"],
          defaults: [
            {"contact_id", ["contact_id", "activity_id", "subject_id"]},
            {"type", ["activity_type"]},
            {"allocation_status", ["allocation_status"]},
            {"effective_allocation_status", ["effective_allocation_status"]},
            {"review_status", ["review_status"]},
            {"approval_status", ["approval_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "contact_allocation_report.v2",
              "model" => "preserved_contact_allocation_rows"
            },
            counts: [
              {"allocation_status_counts", "allocation_status"},
              {"effective_allocation_status_counts", "effective_allocation_status"}
            ]
          }
        }
      },
      planner: %{
        keys: ~w(source_contact_allocation_report contact_allocation_report),
        order: :key_major,
        report_keys: ~w(source_contact_allocation_report contact_allocation_report),
        summary_keys: Enum.flat_map(summary_pairs, &Tuple.to_list/1),
        summary_embedded:
          Map.new(summary_pairs, fn {source, canonical} -> {source, [source, canonical]} end)
      }
    }
  end

  # contact_intent_summary: Contact intent summaries (`contact_intent_summary.v2`), planner only (the candidate refresh request collects them with the contact intents).
  def declaration(:contact_intent_summary),
    do: %{
      planner: %{
        prior_lists: true,
        keys: Collect.keys(["contact_intent_summary"]),
        order: :key_major
      }
    }

  # freshness: Freshness reports (`freshness_report.v1`).
  def declaration(:freshness) do
    keys = Collect.keys(["freshness_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "freshness_report.v1"]},
                {:present, ~w(status freshness_status)}
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  # link_capacity: Link capacity reports (`link_capacity_report.v2`) and relay data path summaries.
  def declaration(:link_capacity) do
    keys = ~w(
      source_link_capacity_report link_capacity_report
      source_relay_data_path_summary relay_data_path_summary
    )

    summary_keys = ~w(
      link_capacity_summary relay_data_path_summary source_link_capacity_summary
      source_relay_data_path_summary
    )

    %{
      refresh: %{
        direct: ~w(
          source_link_capacity_report link_capacity_report source_link_capacity_summary
          link_capacity_summary source_relay_data_path_summary relay_data_path_summary
        ),
        artifact_fields: [
          :artifact,
          "source_link_capacity_summary",
          "link_capacity_summary",
          "source_relay_data_path_summary",
          "relay_data_path_summary",
          "source_link_capacity_report",
          "link_capacity_report"
        ],
        rules: [
          {:summary,
           %{
             count: "station_count",
             model: "artifact_only_link_capacity_summary",
             contract: "link_capacity_summary.v2"
           }},
          {:summary,
           %{
             count: "route_count",
             model: "artifact_only_relay_data_path_summary",
             contract: "relay_data_path_summary.v1"
           }},
          {:report,
           [
             {:rows, [nil, "link_capacity_report.v2"]},
             {:field_in, "source_summary_schema_contract",
              ["link_capacity_summary.v2", "relay_data_path_summary.v1"]}
           ]}
        ],
        review: %{
          type: "link_capacity_review",
          action: "review_link_capacity",
          rows_key: "source_link_capacity",
          embedded: ["source_link_capacity"],
          defaults: [
            {"ground_station_id", ["ground_station_id", "subject_id"]},
            {"required_downlink_mb", ["required_downlink_mb"]},
            {"selected_downlink_shortfall_mb", ["selected_downlink_shortfall_mb"]},
            {"actual_downlink_shortfall_mb", ["actual_downlink_shortfall_mb"]},
            {"downlink_requirement_status", ["downlink_requirement_status"]},
            {"actual_downlink_requirement_status", ["actual_downlink_requirement_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "link_capacity_report.v2",
              "model" => "preserved_link_capacity_rows"
            },
            counts: [
              {"downlink_requirement_status_counts", "downlink_requirement_status"},
              {"actual_downlink_requirement_status_counts", "actual_downlink_requirement_status"}
            ]
          }
        }
      },
      planner: %{
        keys: keys,
        order: :artifact_major,
        report_keys: ~w(link_capacity_report source_link_capacity_report),
        summary_keys: summary_keys,
        summary_embedded: %{}
      }
    }
  end

  # model_acceptance: Model acceptance reports (`model_acceptance_report.v1`).
  def declaration(:model_acceptance) do
    keys = Collect.keys(["model_acceptance_report"])

    counts =
      ~w(model_count accepted_count review_required_count blocked_count unknown_model_count
         validation_level_counts model_ids_by_status model_ids_by_validation_level
         model_ids_by_intended_use)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "model_acceptance_report.v1"]},
                [{:present, ~w(intended_use status)}, {:keys, counts}]
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  # operational_readiness_gate_summary: Operational readiness gate summaries (`operational_readiness_gate_summary.v2`), planner only. An artifact of that contract is itself the summary.
  def declaration(:operational_readiness_gate_summary) do
    keys = Collect.keys(["operational_readiness_gate_summary"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        report_keys: [],
        self: {"operational_readiness_gate_summary.v2", :inherit}
      }
    }
  end

  # operator_review_package: The `operator_review_package` artifacts of a mission state or prior plan (planner only; a prior plan holds the canonical key directly).
  def declaration(:operator_review_package) do
    keys = Collect.keys(["operator_review_package"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        order: :key_major,
        prior_direct: ["operator_review_package"]
      }
    }
  end

  # provider_counteroffer_import_readiness: Provider counteroffer import readiness summaries (planner only).
  def declaration(:provider_counteroffer_import_readiness) do
    keys = Collect.keys(["provider_counteroffer_import_readiness_summary"])

    %{planner: %{keys: keys}}
  end

  # provider_counteroffer_plan_impact: Provider counteroffer plan impact summaries (planner only).
  def declaration(:provider_counteroffer_plan_impact) do
    keys = Collect.keys(["provider_counteroffer_plan_impact_summary"])

    %{planner: %{keys: keys}}
  end

  # quality_gate_summary: The operational quality gate summaries of a mission state or prior plan (planner only; the candidate refresh request preserves them as `QualityGate` reports).
  def declaration(:quality_gate_summary),
    do: %{
      planner: %{
        prior_lists: true,
        keys: Orbital.CampaignEvidence.Families.QualityGate.Collect.summary_keys()
      }
    }

  # refresh_budget: Refresh budget reports (`refresh_budget_report.v1`).
  def declaration(:refresh_budget) do
    keys = Collect.keys(["refresh_budget_report"])

    counts =
      ~w(input_candidate_count kept_candidate_count dropped_candidate_count max_candidate_activities)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report, [{:all, [{:contract, [nil, "refresh_budget_report.v1"]}, {:keys, counts}]}]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  # scheduler_handoff_manifest: The `scheduler_handoff_manifest` artifacts of a mission state or prior plan (planner only; a prior plan holds the canonical key directly).
  def declaration(:scheduler_handoff_manifest) do
    keys = Collect.keys(["scheduler_handoff_manifest"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        order: :key_major,
        prior_direct: ["scheduler_handoff_manifest"]
      }
    }
  end

  # timeline_activity_state: Timeline activity state, status state and approval state artifacts.
  def declaration(:timeline_activity_state) do
    keys =
      Collect.keys(
        ~w(timeline_activity_state timeline_activity_status_state timeline_activity_approval_state)
      )

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        rules: [
          {:report,
           [
             {:field_in, "schema_contract",
              ~w(timeline_activity_state.v2 timeline_activity_status_state.v1
                 timeline_activity_approval_state.v1)},
             {:field_in, "model",
              ~w(artifact_only_timeline_activity_state artifact_only_timeline_activity_status_state
                 artifact_only_timeline_activity_approval_state)}
           ]}
        ]
      },
      planner: %{keys: keys}
    }
  end

  # timeline_integrity: Timeline integrity reports (`timeline_integrity_report.v2`).
  def declaration(:timeline_integrity) do
    keys = Collect.keys(["timeline_integrity_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "timeline_integrity_report.v2"]}]}]
      },
      planner: %{prior_lists: true, keys: keys, self: {"timeline_integrity_report.v2", :as_is}}
    }
  end

  # timeline_preservation_report: The `timeline_preservation_report` artifacts of a mission state or prior plan (planner only). An artifact of that contract is itself the report.
  def declaration(:timeline_preservation_report) do
    %{
      planner: %{
        prior_lists: true,
        keys: Collect.keys(["timeline_preservation_report"]),
        self: {"timeline_preservation_report.v1", :inherit}
      }
    }
  end

  # timeline_preservation_status: The `timeline_preservation_status` artifacts of a mission state or prior plan (planner only). An artifact of that contract is itself the report.
  def declaration(:timeline_preservation_status) do
    %{
      planner: %{
        prior_lists: true,
        keys: Collect.keys(["timeline_preservation_status"]),
        self: {"timeline_preservation_status.v1", :inherit}
      }
    }
  end

  # validation_safety_case: Validation safety case summaries (`validation_safety_case_summary.v2`).
  def declaration(:validation_safety_case) do
    keys = Collect.keys(["validation_safety_case_summary"])

    counts =
      ~w(evidence_count evidence_status_counts evidence_refs_by_status evidence_refs_by_contract
         blocked_evidence_count review_required_evidence_count accepted_evidence_count)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "validation_safety_case_summary.v2"]},
                [{:present, ["status"]}, {:keys, counts}]
              ]}
           ]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end

  @doc "The families declared here."
  @spec families() :: [atom()]
  def families,
    do: [
      :candidate_diff,
      :candidate_rejection,
      :constraint,
      :contact_allocation,
      :contact_intent_summary,
      :freshness,
      :link_capacity,
      :model_acceptance,
      :operational_readiness_gate_summary,
      :operator_review_package,
      :provider_counteroffer_import_readiness,
      :provider_counteroffer_plan_impact,
      :quality_gate_summary,
      :refresh_budget,
      :scheduler_handoff_manifest,
      :timeline_activity_state,
      :timeline_integrity,
      :timeline_preservation_report,
      :timeline_preservation_status,
      :validation_safety_case
    ]
end
