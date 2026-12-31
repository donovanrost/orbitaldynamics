defmodule Orbital.CampaignEvidence.Families.RiskKinds do
  @moduledoc """
  The kinds of risk indicator the strategy score terms count and the risk stage uses to decide
  whether an event already carries a family's pressure.

  One lookup table, `kind => Orbital.Lineage.Match` spec. `match?/2` asks whether one indicator is
  of a kind, `count/2` counts a list of indicators. The kinds ending in `_event` recognise the
  indicators the branch events themselves yield (they suppress the provenance-derived rows of the
  family); the helper kinds at the end are only referenced by the others.
  """

  alias Orbital.Lineage.Match

  @gap %{"type" => "downlink_completion_gap"}

  @doc "Whether `risk` is of `kind`."
  @spec match?(atom(), term()) :: boolean()
  def match?(kind, risk) do
    table = table()
    Match.holds?(Map.fetch!(table, kind), risk, table)
  end

  @doc "How many of `risks` are of `kind`."
  @spec count(atom(), [term()]) :: non_neg_integer()
  def count(kind, risks) do
    table = table()
    spec = Map.fetch!(table, kind)
    Enum.count(risks, &Match.holds?(spec, &1, table))
  end

  @doc "Bind the match table once for repeated counts in the given order."
  def classifier(kinds) do
    table = table()
    specs = Enum.map(kinds, &Map.fetch!(table, &1))

    fn risks ->
      Enum.map(specs, fn spec -> Enum.count(risks, &Match.holds?(spec, &1, table)) end)
    end
  end

  @doc "The kinds, sorted."
  def kinds, do: table() |> Map.keys() |> Enum.sort()

  @doc "The lookup table."
  def table do
    Map.merge(types(), %{
      approval_boundary: %{"type" => "approval_boundary_pressure"},
      candidate_diff_event: [
        %{"feedback_scope" => "candidate_diff"},
        %{"type" => "candidate_diff_replacement"},
        %{"feedback_source" => {:contains, "candidate_diff_report"}}
      ],
      candidate_rejection: [
        %{"feedback_scope" => "candidate_rejection"},
        %{"type" => "candidate_rejection_pressure"}
      ],
      contact_allocation:
        {:all,
         [
           %{"type" => "downlink_completion_gap"},
           {:not, {:ref, :station_reservation_conflict}},
           [
             %{
               "feedback_scope" =>
                 {:in, ["contact_allocation", "contact_allocation_provider_reservation_request"]}
             },
             %{"derivation_reasons" => {:any_prefix, "contact_allocation"}}
           ]
         ]},
      contact_contention: %{
        "type" => "downlink_completion_gap",
        "feedback_scope" => {:in, ["contact_contention", "contact_contention_resolution"]}
      },
      contact_filter: Map.put(@gap, "feedback_scope", "contact_filter"),
      contact_intent: Map.put(@gap, "feedback_scope", "contact_intent"),
      execution_feedback: %{
        "type" =>
          {:in,
           ~w(contact_success_rate_low observation_success_rate_low station_throughput_factor_low
              command_success_rate_low maneuver_success_rate_low
              maneuver_execution_uncertainty_high maneuver_execution_uncertainty_missing)}
      },
      import_readiness: [
        {:ref, :quality_gate_import_readiness},
        {:ref, :readiness_import_readiness}
      ],
      link_capacity: Map.put(@gap, "feedback_scope", "link_capacity"),
      model_acceptance: scope_or_type("model_acceptance", "model_acceptance_pressure"),
      objective_gap_event: %{
        "feedback_scope" => {:in, ["objective_satisfaction", "objective_tradeoff", "score_term"]}
      },
      operational_readiness:
        {:all,
         [
           %{"type" => "operational_readiness_pressure"},
           {:not, {:ref, :readiness_operator_training}},
           {:not, {:ref, :readiness_import_readiness}},
           {:not, {:ref, :readiness_schema_validation}},
           {:not, {:ref, :readiness_resource_availability}}
         ]},
      operational_readiness_event: %{"type" => "operational_readiness_pressure"},
      operational_timeline_event: [
        %{"feedback_scope" => "operational_timeline"},
        %{"feedback_source" => {:contains, "operational_timeline_report"}}
      ],
      operator_training: [
        {:ref, :quality_gate_operator_training},
        {:ref, :readiness_operator_training}
      ],
      provider_counteroffer: [
        %{"feedback_scope" => "provider_counteroffer"},
        %{"type" => "provider_counteroffer_review"}
      ],
      provider_reservation_request: %{"type" => "provider_reservation_request_review"},
      quality_gate:
        {:all,
         [
           %{"type" => "quality_gate_pressure"},
           {:not, {:ref, :quality_gate_operator_training}},
           {:not, {:ref, :quality_gate_schema_validation}},
           {:not, {:ref, :quality_gate_import_readiness}},
           {:not, {:ref, :quality_gate_resource_availability}}
         ]},
      quality_gate_event: %{"type" => "quality_gate_pressure"},
      refresh_budget: scope_or_type("refresh_budget", "refresh_budget_pressure"),
      refresh_freshness: scope_or_type("refresh_freshness", "refresh_freshness_pressure"),
      relay_data_path: %{"type" => "relay_data_path_pressure"},
      resource_availability:
        {:all,
         [
           {:not, %{"feedback_scope" => "resource_filter"}},
           [
             %{"type" => "resource_unavailable"},
             {:ref, :quality_gate_resource_availability},
             {:ref, :readiness_resource_availability},
             %{
               "type" => {:in, ~w(spacecraft_unavailable payload_unavailable
                     spacecraft_degraded_payload_unavailable antenna_unavailable
                     activity_type_suppressed_by_resource_summary
                     activity_type_incompatible_with_resource_summary)}
             }
           ]
         ]},
      resource_filter: %{"feedback_scope" => "resource_filter"},
      resource_margin:
        {:all,
         [
           {:not, %{"feedback_scope" => "resource_filter"}},
           %{"type" => {:in, ~w(fuel_margin_low power_margin_low thermal_margin_c_low)}}
         ]},
      resource_projection: Map.put(@gap, "feedback_scope", "resource_projection"),
      schema_validation: scope_or_type("schema_validation", "schema_validation_pressure"),
      station_calendar:
        {:all,
         [
           {:not, {:ref, :station_reservation_expiration}},
           [
             %{"feedback_scope" => "station_calendar"},
             %{
               "type" =>
                 {:in,
                  ~w(ground_station_reserved ground_station_outage reduced_downlink_capacity)}
             }
           ]
         ]},
      station_reservation_conflict:
        {:all,
         [
           Map.put(@gap, "feedback_scope", "contact_allocation"),
           [
             {:fun, &reservation_conflict_status?/1},
             %{"derivation_reasons" => {:member, "contact_allocation_reservation_conflict"}},
             %{"feedback_source" => {:contains, "reservation_conflict_summary"}}
           ]
         ]},
      station_reservation_expiration: %{
        "station_reservation_expiration_status" => {:in, ["expired", "missing"]}
      },
      storage_downlink: %{
        "type" =>
          {:in, ~w(storage_margin_low downlink_margin_low storage_overflow downlink_shortfall)}
      },
      timeline: [],
      timeline_activity_lifecycle_state_review: %{
        "type" => "timeline_activity_lifecycle_state_review"
      },
      timeline_activity_state: {:ref, :timeline_activity_lifecycle_state_review},
      timeline_diff_event: [
        %{"feedback_scope" => "timeline_diff"},
        %{"type" => "timeline_diff_pressure"},
        %{"feedback_source" => {:contains, "timeline_diff_report"}}
      ],
      timeline_feedback_event: [
        %{"feedback_scope" => "timeline_feedback"},
        %{"feedback_source" => {:contains, "timeline_feedback_report"}}
      ],
      timeline_lifecycle: {:ref, :timeline_lifecycle_state_review},
      validation_refresh: [
        {:all, [%{"type" => "quality_gate_pressure"}, {:ref, :quality_gate_schema_validation}]},
        {:all,
         [%{"type" => "operational_readiness_pressure"}, {:ref, :readiness_schema_validation}]}
      ],
      validation_safety_case:
        scope_or_type("validation_safety_case", "validation_safety_case_pressure")
    })
    |> Map.merge(helpers())
  end

  # Kinds that are one indicator type: `kind => %{"type" => type}`.
  defp types do
    for {kind, type} <- [
          battery_depletion: "battery_depletion",
          candidate_diff: "candidate_diff_pressure",
          command_window: "command_window_pressure",
          maneuver_review: "maneuver_review_pressure",
          objective_gap: "objective_gap_pressure",
          operational_timeline: "operational_timeline_pressure",
          timeline_dependency_impact: "timeline_dependency_impact",
          timeline_diff: "timeline_diff_pressure",
          timeline_feedback: "timeline_feedback_pressure",
          timeline_integrity: "timeline_integrity_issue",
          timeline_lifecycle_state_review: "timeline_lifecycle_state_review",
          timeline_precondition: "timeline_activity_precondition_review",
          timeline_preservation: "timeline_preservation_review",
          timeline_publication: "timeline_publication_pressure",
          timeline_transition_application: "timeline_transition_application_pressure"
        ],
        into: %{},
        do: {kind, %{"type" => type}}
  end

  defp helpers do
    quality_gate = %{"type" => "quality_gate_pressure"}
    readiness = %{"type" => "operational_readiness_pressure"}

    gate_contract = fn name ->
      %{
        {:path, ["source_quality_gate_report", "schema_contract"]} =>
          "operational_quality_gate_#{name}_summary.v1"
      }
    end

    counts = fn fields -> Map.new(fields, &{&1, {:numeric_not_in, [nil, 0, 0.0]}}) end
    maps = fn fields -> Enum.map(fields, &%{&1 => :map}) end

    resource_fields =
      ~w(resource_availability_reason_counts unavailable_resource_reason_counts blocked_contact_ids_by_blocking_dimension)

    %{
      quality_gate_operator_training:
        {:all,
         [
           quality_gate,
           [
             %{"gate_id" => "operator_training"},
             %{"operator_training_requirement_count" => {:not_in, [nil, 0]}},
             gate_contract.("operator_training")
           ]
         ]},
      readiness_operator_training:
        {:all,
         [
           readiness,
           [
             %{"readiness_gate_id" => "operator_training"},
             %{"operator_training_requirement_count" => {:not_in, [nil, 0]}},
             %{"operator_training_requirement_counts" => :map}
             | Enum.map(
                 ~w(required_operator_roles required_training_ids required_certification_ids required_qualification_ids),
                 &%{&1 => {:not_in, [nil, []]}}
               )
           ]
         ]},
      quality_gate_import_readiness:
        {:all,
         [
           quality_gate,
           [
             %{"import_blocked" => true},
             %{"freshness_review_required" => true},
             %{"import_preparation_required" => true},
             gate_contract.("import_readiness")
             | maps.(
                 ~w(freshness_status_counts import_status_counts scheduler_handoff_status_counts)
               )
           ]
         ]},
      readiness_import_readiness:
        {:all,
         [
           readiness,
           [
             %{"readiness_gate_id" => {:in, ["scheduler_handoff", "import_readiness"]}},
             %{"import_blocked" => true},
             %{"freshness_review_required" => true},
             %{"import_preparation_required" => true}
             | Enum.map(
                 ~w(import_readiness_row_count manifest_review_required_count blocked_import_count missing_import_count invalid_scheduler_handoff_count),
                 &counts.([&1])
               ) ++
                 maps.(
                   ~w(freshness_status_counts import_status_counts scheduler_handoff_status_counts)
                 )
           ]
         ]},
      quality_gate_resource_availability:
        {:all,
         [
           quality_gate,
           [
             %{"gate_id" => "resource_availability"},
             counts.(["resource_availability_pressure_count"]),
             gate_contract.("unavailable_resource")
             | maps.(resource_fields)
           ]
         ]},
      readiness_resource_availability:
        {:all,
         [
           readiness,
           [
             %{"readiness_gate_id" => "resource_availability"},
             counts.(["resource_availability_pressure_count"])
             | maps.(resource_fields)
           ]
         ]},
      quality_gate_schema_validation:
        {:all,
         [
           quality_gate,
           [
             %{"schema_validation_import_blocked" => true},
             %{"schema_validation_status_counts" => :map},
             gate_contract.("schema_validation")
           ]
         ]},
      readiness_schema_validation:
        {:all,
         [
           readiness,
           [
             %{"schema_validation_import_blocked" => true},
             %{"schema_validation_status_counts" => :map},
             %{"failed_schema_validation_quality_gate_row_ids" => {:not_in, [nil, []]}}
             | Enum.map(
                 ~w(row fail error warning remediation),
                 &counts.(["schema_validation_#{&1}_count"])
               )
           ]
         ]}
    }
  end

  defp scope_or_type(scope, type),
    do: [%{"feedback_scope" => scope}, %{"type" => type}]

  # A reservation match status that is neither blank nor an owner match.
  @owner_matches [nil, "", "matched", "owner_matched", "owned", "owner"]
  defp reservation_conflict_status?(%{"station_reservation_match_status" => status}),
    do: normalize(status) not in @owner_matches

  defp reservation_conflict_status?(_risk), do: false

  defp normalize(status) when is_atom(status) and not is_nil(status),
    do: status |> Atom.to_string() |> normalize()

  defp normalize(status) when is_binary(status), do: status |> String.trim() |> String.downcase()
  defp normalize(status), do: status
end
