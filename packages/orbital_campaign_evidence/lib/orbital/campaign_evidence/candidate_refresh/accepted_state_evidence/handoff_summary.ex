defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.HandoffSummary do
  @moduledoc """
  Validation and normalisation of embedded candidate-refresh handoff summaries.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidenceAuthority

  @build_encoding_unsafe_reasons ProjectionSpec.build_encoding_unsafe_reasons()
  @max_encoding_projection_actions ProjectionSpec.max_encoding_projection_actions()
  @max_encoding_projection_paths ProjectionSpec.max_encoding_projection_paths()
  @max_encoding_projection_segment_bytes ProjectionSpec.max_encoding_projection_segment_bytes()
  @max_encoding_projection_segments ProjectionSpec.max_encoding_projection_segments()
  @max_issues ProjectionSpec.max_issues()
  @max_list_entries EvidenceSpec.max_list_entries()
  @max_review_reasons ProjectionSpec.max_review_reasons()

  @doc false
  def handoff_surface_issues(ref_summary, provenance_summary) do
    []
    |> Issue.maybe(
      not is_map(ref_summary),
      "candidate_refresh_evidence_authority_summary_missing",
      "$.candidate_refresh.accepted_planning_state.evidence_authority"
    )
    |> Issue.maybe(
      not is_map(provenance_summary),
      "candidate_refresh_evidence_authority_summary_missing",
      "$.candidate_refresh.provenance.accepted_planning_state.evidence_authority"
    )
    |> Issue.maybe(
      is_map(ref_summary) and is_map(provenance_summary) and ref_summary != provenance_summary,
      "candidate_refresh_evidence_authority_summary_mismatch",
      "$.candidate_refresh.provenance.accepted_planning_state.evidence_authority"
    )
  end

  @doc false
  def embedded_issues(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "issues") do
      {:ok, issues} ->
        case Bounds.list_items(issues, @max_issues) do
          {:ok, items} ->
            Enum.flat_map(items, &embedded_issue/1)

          {:oversize, items} ->
            [
              Issue.new(
                "invalid_embedded_evidence_authority_issues_shape",
                "$.issues",
                "max_issues_exceeded",
                Support.safe_project_action("accepted_planning_state")
              )
              | Enum.flat_map(items, &embedded_issue/1)
            ]

          {:improper, _items} ->
            [
              Issue.new(
                "invalid_embedded_evidence_authority_issues_shape",
                "$.issues",
                nil,
                Support.safe_project_action("accepted_planning_state")
              )
            ]
        end

      _result ->
        []
    end
  end

  @doc false
  def embedded_review_reasons(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "review_reasons") do
      {:ok, reasons} ->
        review_reasons_value(reasons)

      {:alias_collision, _key} ->
        {[],
         [
           Issue.new(
             "atom_string_alias_collision",
             "$.evidence_authority.review_reasons",
             nil,
             Support.safe_project_action("accepted_planning_state")
           )
         ]}

      _result ->
        {[], []}
    end
  end

  @doc false
  def embedded_projection_paths(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "accepted_state_encoding_projection_paths") do
      {:ok, paths} ->
        projection_paths_value(paths)

      {:alias_collision, _key} ->
        {[],
         [
           Issue.new(
             "atom_string_alias_collision",
             "$.evidence_authority.accepted_state_encoding_projection_paths",
             nil,
             Support.safe_project_action("accepted_planning_state")
           )
         ]}

      _result ->
        {[], []}
    end
  end

  @doc false
  def embedded_projection_actions(%{} = summary) do
    case EvidenceValues.fetch_public_field(summary, "build_encoding_projection_actions") do
      {:ok, actions} ->
        projection_actions_value(actions)

      {:alias_collision, _key} ->
        {[],
         [
           Issue.new(
             "atom_string_alias_collision",
             "$.evidence_authority.build_encoding_projection_actions",
             nil,
             Support.safe_project_action("accepted_planning_state")
           )
         ]}

      _result ->
        {[], []}
    end
  end

  @doc false
  def embedded_projection_required(%{} = summary, incoming_projection_paths) do
    field_path = "$.evidence_authority.accepted_state_encoding_projection_required"

    case EvidenceValues.fetch_public_field(summary, "accepted_state_encoding_projection_required") do
      {:ok, true} ->
        {true, []}

      {:ok, false} ->
        {incoming_projection_paths != [], []}

      {:ok, value} ->
        {true,
         [
           Issue.new(
             "invalid_evidence_authority_projection_required_shape",
             field_path,
             EvidenceValues.encoded_value(value),
             Support.safe_project_action("accepted_planning_state")
           )
         ]}

      {:alias_collision, _key} ->
        {true,
         [
           Issue.new(
             "atom_string_alias_collision",
             field_path,
             nil,
             Support.safe_project_action("accepted_planning_state")
           )
         ]}

      _result ->
        {incoming_projection_paths != [], []}
    end
  end

  @doc false
  def projection_summary_invariant_issues(
        review_reasons,
        projection_paths,
        projection_required?,
        projection_actions,
        shape_issues
      ) do
    []
    |> Issue.maybe(
      shape_issues != [] and projection_actions == [],
      "invalid_evidence_authority_projection_summary",
      "$.evidence_authority",
      "malformed_summary_requires_projection",
      Support.safe_project_action("accepted_planning_state")
    )
    |> Issue.maybe(
      projection_required? == true and projection_actions == [],
      "invalid_evidence_authority_projection_summary",
      "$.evidence_authority.accepted_state_encoding_projection_required",
      "projection_required_without_actions",
      Support.safe_project_action("accepted_planning_state")
    )
    |> Issue.maybe(
      projection_paths != [] and projection_actions == [],
      "invalid_evidence_authority_projection_summary",
      "$.evidence_authority.accepted_state_encoding_projection_paths",
      "projection_paths_without_actions",
      Support.safe_project_action("accepted_planning_state")
    )
    |> Issue.maybe(
      Enum.any?(review_reasons, &(&1 in @build_encoding_unsafe_reasons)) and
        projection_actions == [],
      "invalid_evidence_authority_projection_summary",
      "$.evidence_authority.review_reasons",
      "unsafe_review_reason_without_actions",
      Support.safe_project_action("accepted_planning_state")
    )
  end

  defp review_reasons_value(reasons) when is_list(reasons) do
    case Bounds.list_items(reasons, @max_review_reasons) do
      {:ok, items} ->
        review_reason_items(items)

      {:oversize, items} ->
        {valid_reasons, issues} = review_reason_items(items)

        {valid_reasons,
         [
           Issue.new(
             "invalid_evidence_authority_review_reasons_shape",
             "$.evidence_authority.review_reasons",
             "max_review_reasons_exceeded",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}

      {:improper, items} ->
        {valid_reasons, issues} = review_reason_items(items)

        {valid_reasons,
         [
           Issue.new(
             "invalid_evidence_authority_review_reasons_shape",
             "$.evidence_authority.review_reasons",
             "improper_review_reasons",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}
    end
  end

  defp review_reasons_value(_reasons) do
    {[],
     [
       Issue.new(
         "invalid_evidence_authority_review_reasons_shape",
         "$.evidence_authority.review_reasons",
         nil,
         Support.safe_project_action("accepted_planning_state")
       )
     ]}
  end

  defp review_reason_items(items) do
    Enum.reduce(items, {[], []}, fn reason, {reasons, issues} ->
      case review_reason_value(reason) do
        {:ok, reason} ->
          {[reason | reasons], issues}

        {:error, detail} ->
          {reasons,
           [
             Issue.new(
               "invalid_evidence_authority_review_reasons_shape",
               "$.evidence_authority.review_reasons",
               detail,
               Support.safe_project_action("accepted_planning_state")
             )
             | issues
           ]}
      end
    end)
    |> then(fn {reasons, issues} ->
      {reasons |> Enum.uniq() |> Enum.sort(), Enum.reverse(issues)}
    end)
  end

  defp review_reason_value(reason) when is_binary(reason) do
    case EvidenceValues.bounded_binary(reason) do
      {:ok, ""} -> {:error, "empty_review_reason"}
      {:ok, reason} -> {:ok, reason}
      {:error, detail} -> {:error, detail}
    end
  end

  defp review_reason_value(_reason), do: {:error, "invalid_review_reason"}

  defp projection_paths_value(paths) when is_list(paths) do
    case Bounds.list_items(paths, @max_encoding_projection_paths) do
      {:ok, items} ->
        projection_path_items(items)

      {:oversize, items} ->
        {_valid_paths, issues} = projection_path_items(items)

        {["$.accepted_planning_state"],
         [
           Issue.new(
             "invalid_evidence_authority_projection_paths_shape",
             "$.evidence_authority.accepted_state_encoding_projection_paths",
             "max_projection_paths_exceeded",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}

      {:improper, items} ->
        {_valid_paths, issues} = projection_path_items(items)

        {["$.accepted_planning_state"],
         [
           Issue.new(
             "invalid_evidence_authority_projection_paths_shape",
             "$.evidence_authority.accepted_state_encoding_projection_paths",
             "improper_projection_paths",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}
    end
  end

  defp projection_paths_value(_paths) do
    {[],
     [
       Issue.new(
         "invalid_evidence_authority_projection_paths_shape",
         "$.evidence_authority.accepted_state_encoding_projection_paths",
         nil,
         Support.safe_project_action("accepted_planning_state")
       )
     ]}
  end

  defp projection_path_items(items) do
    Enum.reduce(items, {[], []}, fn path, {paths, issues} ->
      case projection_path_value(path) do
        {:ok, path} ->
          {[path | paths], issues}

        {:error, detail} ->
          {paths,
           [
             Issue.new(
               "invalid_evidence_authority_projection_paths_shape",
               "$.evidence_authority.accepted_state_encoding_projection_paths",
               detail,
               Support.safe_project_action("accepted_planning_state")
             )
             | issues
           ]}
      end
    end)
    |> then(fn {paths, issues} ->
      {paths |> Enum.uniq() |> Enum.sort(), Enum.reverse(issues)}
    end)
  end

  defp projection_path_value(path) when is_binary(path) do
    case EvidenceValues.bounded_binary(path) do
      {:ok, path} ->
        if Support.accepted_state_encoding_path?(path) do
          {:ok, path}
        else
          {:error, "invalid_projection_path"}
        end

      {:error, detail} ->
        {:error, detail}
    end
  end

  defp projection_path_value(_path), do: {:error, "invalid_projection_path"}

  @doc false
  def projection_actions_value(actions) when is_list(actions) do
    case Bounds.list_items(actions, @max_encoding_projection_actions) do
      {:ok, items} ->
        projection_action_items(items)

      {:oversize, items} ->
        {_valid_actions, issues} = projection_action_items(items)

        {[Support.safe_project_action("accepted_planning_state")],
         [
           Issue.new(
             "invalid_evidence_authority_projection_actions_shape",
             "$.evidence_authority.build_encoding_projection_actions",
             "max_projection_actions_exceeded",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}

      {:improper, items} ->
        {_valid_actions, issues} = projection_action_items(items)

        {[Support.safe_project_action("accepted_planning_state")],
         [
           Issue.new(
             "invalid_evidence_authority_projection_actions_shape",
             "$.evidence_authority.build_encoding_projection_actions",
             "improper_projection_actions",
             Support.safe_project_action("accepted_planning_state")
           )
           | issues
         ]}
    end
  end

  def projection_actions_value(_actions) do
    {[Support.safe_project_action("accepted_planning_state")],
     [
       Issue.new(
         "invalid_evidence_authority_projection_actions_shape",
         "$.evidence_authority.build_encoding_projection_actions",
         nil,
         Support.safe_project_action("accepted_planning_state")
       )
     ]}
  end

  defp projection_action_items(items) do
    Enum.reduce(items, {[], []}, fn action, {actions, issues} ->
      case projection_action_value(action) do
        {:ok, action} ->
          {[action | actions], issues}

        {:error, detail} ->
          {actions,
           [
             Issue.new(
               "invalid_evidence_authority_projection_actions_shape",
               "$.evidence_authority.build_encoding_projection_actions",
               detail,
               Support.safe_project_action("accepted_planning_state")
             )
             | issues
           ]}
      end
    end)
    |> then(fn {actions, issues} ->
      {actions |> Enum.uniq() |> Enum.sort_by(&Support.projection_action_sort_key/1),
       Enum.reverse(issues)}
    end)
  end

  defp projection_action_value(%{} = action) do
    with {:ok, scope} <-
           projection_action_text(action, "scope", [
             "accepted_planning_state",
             "candidate_refresh"
           ]),
         {:ok, action_name} <-
           projection_action_text(action, "action", ["delete", "sanitize_map", "safe_project"]),
         {:ok, segments} <- projection_action_segments(action),
         true <- projection_action_allowed?(action_name, segments) do
      {:ok, %{"scope" => scope, "action" => action_name, "segments" => segments}}
    else
      _result -> {:error, "invalid_projection_action"}
    end
  end

  defp projection_action_value(_action), do: {:error, "invalid_projection_action"}

  defp projection_action_text(action, key, allowed) do
    case EvidenceValues.fetch_public_field(action, key) do
      {:ok, value} when is_binary(value) ->
        case EvidenceValues.bounded_binary(value) do
          {:ok, value} -> if value in allowed, do: {:ok, value}, else: :error
          {:error, _reason} -> :error
        end

      _result ->
        :error
    end
  end

  defp projection_action_segments(action) do
    case EvidenceValues.fetch_public_field(action, "segments") do
      {:ok, segments} when is_list(segments) ->
        case Bounds.list_items(segments, @max_encoding_projection_segments) do
          {:ok, items} -> projection_segment_items(items, [])
          _result -> :error
        end

      _result ->
        :error
    end
  end

  defp projection_segment_items([], acc), do: {:ok, Enum.reverse(acc)}

  defp projection_segment_items([segment | rest], acc) when is_binary(segment) do
    if byte_size(segment) <= @max_encoding_projection_segment_bytes and String.valid?(segment) do
      projection_segment_items(rest, [segment | acc])
    else
      :error
    end
  end

  defp projection_segment_items([segment | rest], acc) when is_integer(segment) do
    if segment >= 0 and segment < @max_list_entries do
      projection_segment_items(rest, [segment | acc])
    else
      :error
    end
  end

  defp projection_segment_items(_segments, _acc), do: :error

  defp projection_action_allowed?("safe_project", []), do: true
  defp projection_action_allowed?("safe_project", _segments), do: false
  defp projection_action_allowed?("delete", []), do: false
  defp projection_action_allowed?(_action, _segments), do: true

  defp embedded_issue(%{} = row) do
    reason = embedded_issue_reason(EvidenceValues.field(row, "reason"))
    path = embedded_issue_path(EvidenceValues.field(row, "path"))

    projection_action =
      if reason in @build_encoding_unsafe_reasons and Support.accepted_state_encoding_path?(path) do
        Support.safe_project_action("accepted_planning_state")
      end

    [
      Issue.new(
        reason,
        path,
        embedded_issue_detail(EvidenceValues.field(row, "detail")),
        projection_action
      )
    ]
  end

  defp embedded_issue(_row),
    do: [
      Issue.new(
        "invalid_embedded_evidence_authority_issue_shape",
        "$.issues",
        nil,
        Support.safe_project_action("accepted_planning_state")
      )
    ]

  defp embedded_issue_reason(value) do
    case AcceptedStateEvidenceAuthority.summary_text(value) do
      nil -> "invalid_embedded_evidence_authority_issue_reason"
      reason -> reason
    end
  end

  defp embedded_issue_path(value) do
    case AcceptedStateEvidenceAuthority.summary_text(value) do
      "$" <> _rest = path -> path
      _value -> "$.issues"
    end
  end

  defp embedded_issue_detail(nil), do: nil
  defp embedded_issue_detail(value), do: EvidenceValues.encoded_value(value)

  @doc false
  def candidate_refresh_artifact?(%{} = value) do
    EvidenceValues.field(value, "schema_contract") == "candidate_refresh.v2" or
      EvidenceValues.field(value, "artifact_type") == "candidate_refresh"
  end
end
