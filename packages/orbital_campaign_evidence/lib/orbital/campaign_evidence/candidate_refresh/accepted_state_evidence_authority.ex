defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidenceAuthority do
  @moduledoc """
  Builds the accepted-state OrbitData evidence-authority summary carried by candidate refresh.

  Public entry points for summarising an accepted planning state, a refresh wrapper or an
  already-built candidate-refresh handoff. Covariance acceptance rules live in
  `Orbital.OrbitData.CovarianceRules`; the bounded wrapper scan lives in
  `AcceptedStateEvidence.TransactionScan`.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.CovarianceStateChecks
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.CovarianceIssues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.HandoffSummary
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support

  @accepted_state_projection_fields ProjectionSpec.accepted_state_projection_fields()
  @encoding_projection_fields ProjectionSpec.encoding_projection_fields()
  @handoff_surfaces ProjectionSpec.handoff_surfaces()
  @max_abs_integer ProjectionSpec.max_abs_integer()
  @max_binary_bytes EvidenceSpec.max_binary_bytes()
  @max_encoding_projection_paths ProjectionSpec.max_encoding_projection_paths()
  @max_encoding_projection_segment_bytes ProjectionSpec.max_encoding_projection_segment_bytes()
  @max_list_entries EvidenceSpec.max_list_entries()
  @max_map_entries EvidenceSpec.max_map_entries()
  @max_review_reasons ProjectionSpec.max_review_reasons()
  @max_scan_depth ProjectionSpec.max_scan_depth()
  @max_scan_nodes ProjectionSpec.max_scan_nodes()
  @max_spacecraft_states ProjectionSpec.max_spacecraft_states()
  @refresh_encoding_redaction ProjectionSpec.refresh_encoding_redaction()
  @refresh_projection_fields ProjectionSpec.refresh_projection_fields()
  @schema_contract ProjectionSpec.schema_contract()
  @warning_message ProjectionSpec.warning_message()

  def schema_contract, do: @schema_contract

  def warning_message, do: @warning_message

  def accepted_state_projection_fields, do: @accepted_state_projection_fields

  def refresh_projection_fields, do: @refresh_projection_fields

  def encoding_projection_fields, do: @encoding_projection_fields

  def max_encoding_projection_nodes, do: @max_scan_nodes

  def max_encoding_projection_depth, do: @max_scan_depth

  def max_encoding_projection_map_entries, do: @max_map_entries

  def max_encoding_projection_list_entries, do: @max_list_entries

  def max_encoding_projection_binary_bytes, do: @max_binary_bytes

  def max_encoding_projection_segment_bytes, do: @max_encoding_projection_segment_bytes

  def refresh_encoding_redaction, do: @refresh_encoding_redaction

  def encoding_projection_atom_for_key(key), do: Support.atom_for_key(key)

  def encoding_projection_atom_key_token(key), do: Support.atom_key_token(key)

  def review_required?(value), do: Map.get(build(value), "review_required") == true

  def build(%{"schema_contract" => @schema_contract} = summary),
    do: normalize_existing_summary(summary)

  def build(%{} = value) do
    cond do
      HandoffSummary.candidate_refresh_artifact?(value) ->
        candidate_refresh_handoff_summary(value)

      Preflight.refresh_wrapper?(value) ->
        from_refresh_wrapper(value)

      true ->
        from_accepted_state(value)
    end
  end

  def build(value), do: from_accepted_state(value)

  def analyze_refresh_wrapper(%{} = refresh) do
    {summary, refresh, outcome, cursor} =
      CovarianceIssues.analyze_refresh_wrapper_transaction(refresh)

    %{
      refresh: refresh,
      evidence_authority: summary,
      build_encoding_outcome: outcome,
      analysis_cursor: cursor
    }
  end

  def analyze_refresh_wrapper(_refresh) do
    summary =
      base_summary(0, 0)
      |> Map.put("state_evidence_scope", "accepted_planning_state.spacecraft_states")
      |> Preflight.put_issue_summary([
        Issue.new(
          "invalid_candidate_refresh_shape",
          "$.candidate_refresh",
          nil,
          Support.safe_project_action("candidate_refresh")
        )
      ])

    %{
      refresh: @refresh_encoding_redaction,
      evidence_authority: summary,
      build_encoding_outcome: :whole_refresh_redaction,
      analysis_cursor: %{nodes: 0, overflow: true}
    }
  end

  def from_refresh_wrapper(%{} = refresh) do
    {wrapper_issues, _nodes} = Preflight.refresh_wrapper_preflight_result(refresh)

    case EvidenceValues.fetch_public_field(refresh, "accepted_planning_state") do
      {:ok, %{} = accepted_state} ->
        from_accepted_state(accepted_state, wrapper_issues)

      {:ok, _accepted_state} ->
        from_accepted_state(
          %{"spacecraft_states" => []},
          [
            Issue.new(
              "invalid_accepted_state_shape",
              "$.candidate_refresh.accepted_planning_state",
              nil,
              Support.projection_action("candidate_refresh", "delete", ["accepted_planning_state"])
            )
            | wrapper_issues
          ]
        )

      {:alias_collision, _key} ->
        from_accepted_state(
          %{"spacecraft_states" => []},
          [
            Issue.new(
              "atom_string_alias_collision",
              "$.candidate_refresh.accepted_planning_state",
              nil,
              Support.sanitize_map_action("candidate_refresh", [])
            )
            | wrapper_issues
          ]
        )

      _result ->
        from_accepted_state(%{}, wrapper_issues)
    end
  end

  def from_refresh_wrapper(_refresh) do
    from_accepted_state(%{"spacecraft_states" => []}, [
      Issue.new(
        "invalid_candidate_refresh_shape",
        "$.candidate_refresh",
        nil,
        Support.safe_project_action("candidate_refresh")
      )
    ])
  end

  def from_accepted_state(%{} = accepted_state),
    do:
      from_accepted_state(
        accepted_state,
        Preflight.accepted_state_public_preflight_issues(accepted_state)
      )

  def from_accepted_state(accepted_state), do: from_accepted_state(accepted_state, [])

  def from_accepted_state(%{} = accepted_state, boundary_issues) do
    boundary_issues = Preflight.normalize_boundary_issues(boundary_issues)
    {state_shape_issues, states} = spacecraft_states_result(accepted_state)
    maneuver_execution_delta_issues = maneuver_execution_delta_shape_issues(accepted_state)

    state_summaries =
      states
      |> Enum.with_index()
      |> Enum.map(fn {state, index} -> Support.state_summary(state, index) end)

    states_with_evidence =
      Enum.count(state_summaries, &Map.get(&1, :covariance_evidence_present?))

    issues =
      boundary_issues ++
        state_shape_issues ++
        maneuver_execution_delta_issues ++
        CovarianceStateChecks.top_level_covariance_issues(
          accepted_state,
          states_with_evidence > 0,
          "$.accepted_planning_state"
        ) ++ Enum.flat_map(state_summaries, &Map.fetch!(&1, :issues))

    base_summary(Bounds.length_of(states), states_with_evidence)
    |> Map.put("state_evidence_scope", "accepted_planning_state.spacecraft_states")
    |> Preflight.put_issue_summary(issues)
  end

  def from_accepted_state(_accepted_state, boundary_issues) do
    boundary_issues = Preflight.normalize_boundary_issues(boundary_issues)

    base_summary(0, 0)
    |> Map.put("state_evidence_scope", "accepted_planning_state.spacecraft_states")
    |> Preflight.put_issue_summary(
      boundary_issues ++
        [
          Issue.new(
            "invalid_accepted_state_shape",
            "$.accepted_planning_state",
            nil,
            Support.safe_project_action("accepted_planning_state")
          )
        ]
    )
  end

  def candidate_refresh_handoff_summary(%{} = artifact) do
    ref_summary =
      Support.get_in_fields(artifact, ["accepted_planning_state", "evidence_authority"])

    provenance_summary =
      Support.get_in_fields(artifact, [
        "provenance",
        "accepted_planning_state",
        "evidence_authority"
      ])

    normalized_ref_summary = normalize_handoff_summary(ref_summary)
    normalized_provenance_summary = normalize_handoff_summary(provenance_summary)

    embedded_review_reasons =
      handoff_review_reasons(normalized_ref_summary, normalized_provenance_summary)

    embedded_projection_paths =
      handoff_encoding_projection_paths(normalized_ref_summary, normalized_provenance_summary)

    embedded_projection_actions =
      handoff_encoding_projection_actions(normalized_ref_summary, normalized_provenance_summary)

    embedded_projection_required? =
      handoff_encoding_projection_required?(
        normalized_ref_summary,
        normalized_provenance_summary,
        embedded_projection_paths,
        embedded_projection_actions
      )

    embedded_summary =
      cond do
        is_map(normalized_ref_summary) -> normalized_ref_summary
        is_map(normalized_provenance_summary) -> normalized_provenance_summary
        true -> base_summary(0, 0)
      end

    issues =
      HandoffSummary.embedded_issues(embedded_summary) ++
        Preflight.candidate_refresh_handoff_preflight_issues(artifact) ++
        HandoffSummary.handoff_surface_issues(
          normalized_ref_summary,
          normalized_provenance_summary
        )

    embedded_summary
    |> Map.put_new("schema_contract", @schema_contract)
    |> Map.put_new("decision_authority", "no_decision_authority")
    |> Map.put_new("covariance_authority", "metadata_only_not_consumed")
    |> Map.put_new("content_identity_authority", "byte_identity_not_authenticated")
    |> Map.put("carry_through_surfaces", @handoff_surfaces)
    |> Map.put(
      "handoff_status",
      if(issues == [] and embedded_review_reasons == [],
        do: "candidate_refresh_evidence_authority_carried",
        else: "review_required"
      )
    )
    |> Preflight.put_issue_summary(
      issues,
      embedded_review_reasons,
      embedded_projection_required?,
      embedded_projection_paths,
      embedded_projection_actions
    )
  end

  def candidate_refresh_handoff_summary(_artifact) do
    base_summary(0, 0)
    |> Map.put("handoff_status", "review_required")
    |> Preflight.put_issue_summary([
      Issue.new("invalid_candidate_refresh_shape", "$.candidate_refresh")
    ])
  end

  @doc false
  def base_summary(state_count, states_with_evidence) do
    %{
      "schema_contract" => @schema_contract,
      "decision_authority" => "no_decision_authority",
      "covariance_authority" => "metadata_only_not_consumed",
      "content_identity_authority" => "byte_identity_not_authenticated",
      "spacecraft_state_count" => state_count,
      "states_with_covariance_evidence_count" => states_with_evidence,
      "states_missing_covariance_evidence_count" => state_count - states_with_evidence,
      "l6_exclusions" => [
        "no_signature_or_declared_authority_authentication",
        "no_external_covariance_truth_validation",
        "no_covariance_filtering_or_propagation",
        "no_scheduler_authorization"
      ],
      "carry_through_surfaces" => @handoff_surfaces
    }
  end

  defp normalize_existing_summary(%{} = summary) do
    state_count = summary_count(EvidenceValues.field(summary, "spacecraft_state_count"))

    states_with_evidence =
      summary
      |> EvidenceValues.field("states_with_covariance_evidence_count")
      |> summary_count()
      |> min(state_count)

    {incoming_review_reasons, review_reason_issues} =
      HandoffSummary.embedded_review_reasons(summary)

    {incoming_projection_paths, projection_path_issues} =
      HandoffSummary.embedded_projection_paths(summary)

    {incoming_projection_actions, projection_action_issues} =
      HandoffSummary.embedded_projection_actions(summary)

    {incoming_projection_required, projection_required_issues} =
      HandoffSummary.embedded_projection_required(summary, incoming_projection_paths)

    summary_issues =
      summary
      |> HandoffSummary.embedded_issues()
      |> maybe_review_without_issues(summary, incoming_review_reasons)

    projection_invariant_issues =
      HandoffSummary.projection_summary_invariant_issues(
        incoming_review_reasons,
        incoming_projection_paths,
        incoming_projection_required,
        incoming_projection_actions,
        review_reason_issues ++
          projection_path_issues ++
          projection_action_issues ++
          projection_required_issues
      )

    base_summary(state_count, states_with_evidence)
    |> maybe_put_summary_text(
      "state_evidence_scope",
      EvidenceValues.field(summary, "state_evidence_scope")
    )
    |> maybe_put_summary_text("handoff_status", EvidenceValues.field(summary, "handoff_status"))
    |> Preflight.put_issue_summary(
      summary_issues ++
        review_reason_issues ++
        projection_path_issues ++
        projection_required_issues ++
        projection_action_issues ++
        projection_invariant_issues ++
        Preflight.public_preflight_issues(summary, "$.evidence_authority"),
      incoming_review_reasons,
      incoming_projection_required,
      incoming_projection_paths,
      incoming_projection_actions
    )
  end

  defp normalize_handoff_summary(%{} = summary), do: normalize_existing_summary(summary)
  defp normalize_handoff_summary(_summary), do: nil

  defp handoff_review_reasons(ref_summary, provenance_summary) do
    [ref_summary, provenance_summary]
    |> Enum.flat_map(&normalized_handoff_review_reasons/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp normalized_handoff_review_reasons(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "review_reasons") do
      {:ok, reasons} when is_list(reasons) ->
        case Bounds.list_items(reasons, @max_review_reasons) do
          {:ok, items} -> Enum.filter(items, &is_binary/1)
          {:oversize, items} -> Enum.filter(items, &is_binary/1)
          {:improper, items} -> Enum.filter(items, &is_binary/1)
        end

      _result ->
        []
    end
  end

  defp normalized_handoff_review_reasons(_summary), do: []

  defp handoff_encoding_projection_paths(ref_summary, provenance_summary) do
    [ref_summary, provenance_summary]
    |> Enum.flat_map(&normalized_handoff_encoding_projection_paths/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp normalized_handoff_encoding_projection_paths(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "accepted_state_encoding_projection_paths") do
      {:ok, paths} when is_list(paths) ->
        case Bounds.list_items(paths, @max_encoding_projection_paths) do
          {:ok, items} -> Enum.filter(items, &Support.accepted_state_encoding_path?/1)
          {:oversize, _items} -> ["$.accepted_planning_state"]
          {:improper, _items} -> ["$.accepted_planning_state"]
        end

      _result ->
        []
    end
  end

  defp normalized_handoff_encoding_projection_paths(_summary), do: []

  defp handoff_encoding_projection_actions(ref_summary, provenance_summary) do
    [ref_summary, provenance_summary]
    |> Enum.flat_map(&normalized_handoff_encoding_projection_actions/1)
    |> Enum.uniq()
    |> Enum.sort_by(&Support.projection_action_sort_key/1)
  end

  defp normalized_handoff_encoding_projection_actions(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "build_encoding_projection_actions") do
      {:ok, actions} ->
        case HandoffSummary.projection_actions_value(actions) do
          {valid_actions, []} -> valid_actions
          {_valid_actions, _issues} -> [Support.safe_project_action("accepted_planning_state")]
        end

      _result ->
        []
    end
  end

  defp normalized_handoff_encoding_projection_actions(_summary), do: []

  defp handoff_encoding_projection_required?(
         ref_summary,
         provenance_summary,
         projection_paths,
         projection_actions
       ) do
    projection_paths != [] or projection_actions != [] or
      Enum.any?([ref_summary, provenance_summary], fn
        %{} = summary ->
          EvidenceValues.field(summary, "accepted_state_encoding_projection_required") == true

        _summary ->
          false
      end)
  end

  defp summary_count(value) when is_integer(value) and value >= 0 and value <= @max_abs_integer,
    do: value

  defp summary_count(_value), do: 0

  defp maybe_review_without_issues([], summary, []) do
    if EvidenceValues.field(summary, "review_required") == true or
         EvidenceValues.normalized_value(EvidenceValues.field(summary, "status")) ==
           "review_required" do
      [Issue.new("embedded_evidence_authority_review_without_issues", "$.evidence_authority")]
    else
      []
    end
  end

  defp maybe_review_without_issues(issues, _summary, _review_reasons), do: issues

  defp maybe_put_summary_text(summary, key, value) do
    case summary_text(value) do
      nil -> summary
      text -> Map.put(summary, key, text)
    end
  end

  @doc false
  def summary_text(value) when is_binary(value) do
    case EvidenceValues.bounded_binary(value) do
      {:ok, value} -> value
      {:error, _reason} -> nil
    end
  end

  def summary_text(value) when is_atom(value), do: EvidenceValues.atom_value_token(value)
  def summary_text(_value), do: nil

  defp spacecraft_states_result(%{} = accepted_state) do
    field_path = "$.accepted_planning_state.spacecraft_states"

    case EvidenceValues.fetch_public_field(accepted_state, "spacecraft_states") do
      :missing ->
        {[], []}

      {:ok, states} ->
        bounded_spacecraft_states(states, field_path)

      {:alias_collision, _key} ->
        {[
           Issue.new(
             "atom_string_alias_collision",
             field_path,
             nil,
             Support.sanitize_map_action("accepted_planning_state", [])
           )
         ], []}
    end
  end

  defp bounded_spacecraft_states(states, path) when is_list(states) do
    case Bounds.list_items(states, @max_spacecraft_states) do
      {:ok, items} ->
        {[], items}

      {:oversize, _items} ->
        {[
           Issue.new(
             "accepted_state_spacecraft_states_oversize",
             path,
             "max_spacecraft_states_exceeded",
             Support.delete_action("accepted_planning_state", ["spacecraft_states"])
           )
         ], []}

      {:improper, _items} ->
        {[
           Issue.new(
             "invalid_spacecraft_states_shape",
             path,
             nil,
             Support.delete_action("accepted_planning_state", ["spacecraft_states"])
           )
         ], []}
    end
  end

  defp bounded_spacecraft_states(nil, path) do
    {[
       Issue.new(
         "invalid_spacecraft_states_shape",
         path,
         "nil",
         Support.delete_action("accepted_planning_state", ["spacecraft_states"])
       )
     ], []}
  end

  defp bounded_spacecraft_states(states, path),
    do:
      {[
         Issue.new(
           "invalid_spacecraft_states_shape",
           path,
           EvidenceValues.encoded_value(states),
           Support.delete_action("accepted_planning_state", ["spacecraft_states"])
         )
       ], []}

  defp maneuver_execution_delta_shape_issues(%{} = accepted_state) do
    field_path = "$.accepted_planning_state.maneuver_execution_deltas"

    case EvidenceValues.fetch_public_field(accepted_state, "maneuver_execution_deltas") do
      :missing ->
        []

      {:ok, values} when is_list(values) ->
        case Bounds.list_items(values, @max_list_entries) do
          {:ok, _items} ->
            []

          {:oversize, _items} ->
            [
              Issue.new(
                "accepted_state_maneuver_execution_deltas_oversize",
                field_path,
                "max_maneuver_execution_deltas_exceeded",
                Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
              )
            ]

          {:improper, _items} ->
            [
              Issue.new(
                "invalid_maneuver_execution_deltas_shape",
                field_path,
                nil,
                Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
              )
            ]
        end

      {:ok, nil} ->
        [
          Issue.new(
            "invalid_maneuver_execution_deltas_shape",
            field_path,
            "nil",
            Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
          )
        ]

      {:ok, value} ->
        [
          Issue.new(
            "invalid_maneuver_execution_deltas_shape",
            field_path,
            EvidenceValues.encoded_value(value),
            Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
          )
        ]

      {:alias_collision, _key} ->
        [
          Issue.new(
            "atom_string_alias_collision",
            field_path,
            nil,
            Support.sanitize_map_action("accepted_planning_state", [])
          )
        ]
    end
  end
end
