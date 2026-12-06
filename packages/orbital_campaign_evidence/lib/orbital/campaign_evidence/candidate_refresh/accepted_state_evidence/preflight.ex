defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight do
  @moduledoc """
  Public-shape preflight scans over accepted-state values and refresh wrappers.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidenceAuthority

  @auth_claim_keys ProjectionSpec.auth_claim_keys()
  @identity_keys ProjectionSpec.identity_keys()
  @max_encoding_projection_actions ProjectionSpec.max_encoding_projection_actions()
  @max_issues ProjectionSpec.max_issues()
  @max_list_entries EvidenceSpec.max_list_entries()
  @max_map_entries EvidenceSpec.max_map_entries()
  @max_scan_depth ProjectionSpec.max_scan_depth()
  @max_scan_nodes ProjectionSpec.max_scan_nodes()
  @max_spacecraft_states ProjectionSpec.max_spacecraft_states()
  @negative_authority_values ProjectionSpec.negative_authority_values()

  @doc false
  def refresh_wrapper?(%{} = value) do
    Map.has_key?(value, "accepted_planning_state") or
      Map.has_key?(value, :accepted_planning_state)
  end

  @doc false
  def refresh_wrapper_preflight_result(refresh) do
    entries = Support.bounded_entries(refresh)

    root_issues =
      map_size_issue(
        refresh,
        "$.candidate_refresh",
        Support.safe_project_action("candidate_refresh")
      ) ++
        key_shape_issues(
          entries,
          "$.candidate_refresh",
          Support.sanitize_map_action("candidate_refresh", [])
        ) ++
        projection_field_alias_issues(refresh, "$.candidate_refresh", "candidate_refresh", []) ++
        alias_collision_issues(
          entries,
          "$.candidate_refresh",
          Support.sanitize_map_action("candidate_refresh", [])
        )

    {accepted_state_issues, nodes} =
      case EvidenceValues.fetch_public_field(refresh, "accepted_planning_state") do
        {:ok, %{} = accepted_state} ->
          accepted_state_public_preflight_result(accepted_state, 1)

        {:ok, value} ->
          scan_public(
            value,
            "$.accepted_planning_state",
            "accepted_planning_state",
            [],
            0,
            1
          )

        _result ->
          {[], 1}
      end

    entries =
      Enum.reject(entries, fn {key, _value} ->
        match?({:ok, "accepted_planning_state"}, Support.key_token(key))
      end)

    {subtree_issues, nodes} = scan_refresh_wrapper_entries(entries, nodes, [])

    {root_issues ++ accepted_state_issues ++ subtree_issues, nodes}
  end

  defp scan_refresh_wrapper_entries(entries, nodes, issues) do
    Enum.reduce_while(entries, {issues, nodes}, fn {key, value}, {acc_issues, acc_nodes} ->
      if acc_nodes >= @max_scan_nodes do
        {:halt,
         {[
            Issue.new(
              "accepted_state_evidence_node_budget_exceeded",
              "$.candidate_refresh",
              "max_scan_nodes_exceeded",
              Support.safe_project_action("candidate_refresh")
            )
            | acc_issues
          ], acc_nodes}}
      else
        case Support.key_token(key) do
          {:ok, key_name} ->
            {child_issues, child_nodes} =
              scan_public(
                value,
                "$.candidate_refresh." <> key_name,
                "candidate_refresh",
                [key_name],
                1,
                acc_nodes
              )

            {:cont, {acc_issues ++ child_issues, child_nodes}}

          {:error, _reason} ->
            {:cont, {acc_issues, acc_nodes}}
        end
      end
    end)
  end

  @doc false
  def candidate_refresh_handoff_preflight_issues(artifact) do
    top_entries = Support.bounded_entries(artifact)

    top_level_issues =
      map_size_issue(
        artifact,
        "$.candidate_refresh",
        Support.safe_project_action("candidate_refresh")
      ) ++
        key_shape_issues(
          top_entries,
          "$.candidate_refresh",
          Support.sanitize_map_action("candidate_refresh", [])
        ) ++
        projection_field_alias_issues(artifact, "$.candidate_refresh", "candidate_refresh", []) ++
        alias_collision_issues(
          top_entries,
          "$.candidate_refresh",
          Support.sanitize_map_action("candidate_refresh", [])
        )

    accepted_state_issues =
      case EvidenceValues.fetch_public_field(artifact, "accepted_planning_state") do
        {:ok, value} ->
          public_preflight_issues(value, "$.candidate_refresh.accepted_planning_state")

        {:alias_collision, _key} ->
          [
            Issue.new(
              "atom_string_alias_collision",
              "$.candidate_refresh.accepted_planning_state",
              nil,
              Support.sanitize_map_action("candidate_refresh", [])
            )
          ]

        _result ->
          []
      end

    provenance_issues =
      case EvidenceValues.fetch_public_field(artifact, "provenance") do
        {:ok, %{} = provenance} ->
          case EvidenceValues.fetch_public_field(provenance, "accepted_planning_state") do
            {:ok, value} ->
              public_preflight_issues(
                value,
                "$.candidate_refresh.provenance.accepted_planning_state"
              )

            {:alias_collision, _key} ->
              [
                Issue.new(
                  "atom_string_alias_collision",
                  "$.candidate_refresh.provenance.accepted_planning_state",
                  nil,
                  Support.sanitize_map_action("candidate_refresh", ["provenance"])
                )
              ]

            _result ->
              []
          end

        {:alias_collision, _key} ->
          [
            Issue.new(
              "atom_string_alias_collision",
              "$.candidate_refresh.provenance",
              nil,
              Support.sanitize_map_action("candidate_refresh", [])
            )
          ]

        _result ->
          []
      end

    top_level_issues ++ accepted_state_issues ++ provenance_issues
  end

  @doc false
  def normalize_boundary_issues(issues) when is_list(issues) do
    case Bounds.list_items(issues, @max_issues) do
      {:ok, items} ->
        Enum.filter(items, &is_map/1)

      {:oversize, items} ->
        [
          Issue.new("accepted_state_evidence_boundary_issues_oversize", "$.boundary_issues")
          | Enum.filter(items, &is_map/1)
        ]

      {:improper, items} ->
        [
          Issue.new("accepted_state_evidence_boundary_issues_improper", "$.boundary_issues")
          | Enum.filter(items, &is_map/1)
        ]
    end
  end

  def normalize_boundary_issues(_issues),
    do: [Issue.new("accepted_state_evidence_boundary_issues_invalid", "$.boundary_issues")]

  @doc false
  def accepted_state_public_preflight_issues(%{} = accepted_state) do
    accepted_state
    |> accepted_state_public_preflight_result(0)
    |> elem(0)
  end

  defp accepted_state_public_preflight_result(%{} = accepted_state, nodes) do
    {root_issues, nodes} = accepted_state_root_public_preflight_result(accepted_state, nodes)

    {container_issues, nodes} =
      accepted_state_container_public_preflight_result(accepted_state, nodes)

    {root_issues ++ container_issues, nodes}
  end

  defp accepted_state_root_public_preflight_result(%{} = accepted_state, nodes) do
    path = "$.accepted_planning_state"
    scope = "accepted_planning_state"
    entries = Support.bounded_entries(accepted_state)

    own_issues =
      map_size_issue(accepted_state, path, Support.safe_project_action(scope)) ++
        key_shape_issues(entries, path, Support.sanitize_map_action(scope, [])) ++
        projection_field_alias_issues(accepted_state, path, scope, []) ++
        alias_collision_issues(entries, path, Support.sanitize_map_action(scope, [])) ++
        identity_claim_issues(entries, path)

    entries =
      Enum.reject(entries, fn {key, _value} ->
        case Support.key_token(key) do
          {:ok, key_name} -> key_name in ["spacecraft_states", "maneuver_execution_deltas"]
          {:error, _reason} -> false
        end
      end)

    if nodes >= @max_scan_nodes do
      {[
         Issue.new(
           "accepted_state_evidence_node_budget_exceeded",
           path,
           "max_scan_nodes_exceeded",
           Support.safe_project_action(scope)
         )
         | own_issues
       ], nodes}
    else
      scan_entries(entries, path, scope, [], 0, nodes + 1, own_issues)
    end
  end

  defp accepted_state_container_public_preflight_result(%{} = accepted_state, nodes) do
    case EvidenceValues.fetch_public_field(accepted_state, "spacecraft_states") do
      {:ok, states} when is_list(states) ->
        case Bounds.list_items(states, @max_spacecraft_states) do
          {:ok, items} -> state_container_public_preflight_result(items, nodes)
          _result -> {[], nodes}
        end

      _result ->
        {[], nodes}
    end
  end

  defp state_container_public_preflight_result(states, nodes) do
    states
    |> Enum.with_index()
    |> Enum.reduce_while({[], nodes}, fn {state, index}, {issues, nodes} ->
      if nodes >= @max_scan_nodes do
        {:halt,
         {[
            Issue.new(
              "accepted_state_evidence_node_budget_exceeded",
              "$.accepted_planning_state.spacecraft_states",
              "max_scan_nodes_exceeded",
              Support.safe_project_action("accepted_planning_state")
            )
            | issues
          ], nodes}}
      else
        {state_issues, nodes} = state_container_public_preflight_issues(state, index, nodes)
        {:cont, {issues ++ state_issues, nodes}}
      end
    end)
  end

  defp state_container_public_preflight_issues(%{} = state, index, nodes) do
    state_path = "$.accepted_planning_state.spacecraft_states[#{index}]"

    ~w(quality metadata provenance source)
    |> Enum.reduce_while({[], nodes}, fn key, {issues, nodes} ->
      if nodes >= @max_scan_nodes do
        {:halt,
         {[
            Issue.new(
              "accepted_state_evidence_node_budget_exceeded",
              state_path,
              "max_scan_nodes_exceeded",
              Support.safe_project_action("accepted_planning_state")
            )
            | issues
          ], nodes}}
      else
        case EvidenceValues.fetch_public_field(state, key) do
          {:ok, %{} = container} ->
            {container_issues, nodes} =
              scan_public(
                container,
                state_path <> "." <> key,
                "accepted_planning_state",
                ["spacecraft_states", index, key],
                1,
                nodes
              )

            {:cont, {issues ++ container_issues, nodes}}

          _result ->
            {:cont, {issues, nodes}}
        end
      end
    end)
  end

  defp state_container_public_preflight_issues(_state, _index, nodes), do: {[], nodes}

  @doc false
  def public_preflight_issues(term, path) do
    {issues, _nodes} = scan_public(term, path, projection_scope(path), [], 0, 0)
    issues
  end

  defp projection_scope("$.accepted_planning_state"), do: "accepted_planning_state"

  defp projection_scope("$.candidate_refresh.accepted_planning_state"),
    do: "accepted_planning_state"

  defp projection_scope("$.candidate_refresh.provenance.accepted_planning_state"),
    do: "accepted_planning_state"

  defp projection_scope("$.candidate_refresh"), do: "candidate_refresh"
  defp projection_scope(_path), do: nil

  defp scan_public(_term, path, scope, segments, _depth, nodes) when nodes >= @max_scan_nodes do
    {[
       Issue.new(
         "accepted_state_evidence_node_budget_exceeded",
         path,
         "max_scan_nodes_exceeded",
         Support.delete_action(scope, segments)
       )
     ], nodes}
  end

  defp scan_public(_term, path, scope, segments, depth, nodes) when depth > @max_scan_depth do
    {[
       Issue.new(
         "accepted_state_evidence_shape_deep",
         path,
         "max_scan_depth_exceeded",
         Support.delete_action(scope, segments)
       )
     ], nodes + 1}
  end

  defp scan_public(%{} = map, path, scope, segments, depth, nodes) do
    entries = Support.bounded_entries(map)

    own_issues =
      map_size_issue(map, path, Support.safe_project_action(scope)) ++
        key_shape_issues(entries, path, Support.sanitize_map_action(scope, segments)) ++
        projection_field_alias_issues(map, path, scope, segments) ++
        alias_collision_issues(entries, path, Support.sanitize_map_action(scope, segments)) ++
        identity_claim_issues(entries, path)

    scan_entries(entries, path, scope, segments, depth, nodes + 1, own_issues)
  end

  defp scan_public(values, path, scope, segments, depth, nodes) when is_list(values) do
    case Bounds.list_items(values, @max_list_entries) do
      {:ok, items} ->
        scan_list_items(items, path, scope, segments, depth, nodes + 1, [])

      {:oversize, items} ->
        scan_list_items(
          items,
          path,
          scope,
          segments,
          depth,
          nodes + 1,
          [
            Issue.new(
              "accepted_state_evidence_shape_oversize",
              path,
              "max_list_entries_exceeded",
              Support.delete_action(scope, segments)
            )
          ]
        )

      {:improper, items} ->
        scan_list_items(
          items,
          path,
          scope,
          segments,
          depth,
          nodes + 1,
          [
            Issue.new(
              "accepted_state_evidence_improper_list_shape",
              path,
              nil,
              Support.delete_action(scope, segments)
            )
          ]
        )
    end
  end

  defp scan_public(value, path, scope, segments, _depth, nodes),
    do: {scalar_shape_issues(value, path, Support.delete_action(scope, segments)), nodes + 1}

  defp scan_entries(entries, path, scope, segments, depth, nodes, issues) do
    Enum.reduce_while(entries, {issues, nodes}, fn {key, value}, {acc_issues, acc_nodes} ->
      if acc_nodes >= @max_scan_nodes do
        {:halt,
         {[
            Issue.new(
              "accepted_state_evidence_node_budget_exceeded",
              path,
              "max_scan_nodes_exceeded",
              Support.delete_action(scope, segments)
            )
            | acc_issues
          ], acc_nodes}}
      else
        child_segments = segments_for(segments, key)

        {child_issues, child_nodes} =
          scan_public(
            value,
            Support.path_for(path, key),
            scope,
            child_segments,
            depth + 1,
            acc_nodes
          )

        {:cont, {acc_issues ++ child_issues, child_nodes}}
      end
    end)
  end

  defp scan_list_items(items, path, scope, segments, depth, nodes, issues) do
    items
    |> Enum.with_index()
    |> Enum.reduce_while({issues, nodes}, fn {value, index}, {acc_issues, acc_nodes} ->
      if acc_nodes >= @max_scan_nodes do
        {:halt,
         {[
            Issue.new(
              "accepted_state_evidence_node_budget_exceeded",
              path,
              "max_scan_nodes_exceeded",
              Support.delete_action(scope, segments)
            )
            | acc_issues
          ], acc_nodes}}
      else
        {child_issues, child_nodes} =
          scan_public(
            value,
            path <> "[#{index}]",
            scope,
            segments ++ [index],
            depth + 1,
            acc_nodes
          )

        {:cont, {acc_issues ++ child_issues, child_nodes}}
      end
    end)
  end

  defp segments_for(segments, key) do
    case Support.key_token(key) do
      {:ok, key_name} -> segments ++ [key_name]
      {:error, _reason} -> segments
    end
  end

  @doc false
  def map_size_issue(map, path, projection_action) do
    if map_size(map) > @max_map_entries do
      [
        Issue.new(
          "accepted_state_evidence_shape_oversize",
          path,
          "max_map_entries_exceeded",
          projection_action
        )
      ]
    else
      []
    end
  end

  @doc false
  def key_shape_issues(entries, path, projection_action) do
    Enum.flat_map(entries, fn {key, _value} ->
      case Support.key_token(key) do
        {:ok, _key} ->
          []

        {:error, reason} ->
          [Issue.new(reason, path <> ".unsupported_key", nil, projection_action)]
      end
    end)
  end

  @doc false
  def alias_collision_issues(entries, path, projection_action) do
    entries
    |> Enum.flat_map(fn {key, _value} ->
      case Support.alias_key_token(key) do
        {:ok, name} -> [{name, Bounds.key_form(key)}]
        {:error, _reason} -> []
      end
    end)
    |> Enum.group_by(fn {name, _form} -> name end, fn {_name, form} -> form end)
    |> Enum.flat_map(fn {name, forms} ->
      unique_forms = Enum.uniq(forms)

      if :atom in unique_forms and :string in unique_forms do
        [Issue.new("atom_string_alias_collision", path <> "." <> name, nil, projection_action)]
      else
        []
      end
    end)
  end

  @doc false
  def projection_field_alias_issues(%{} = map, path, "candidate_refresh", segments) do
    projection_field_alias_issues(
      map,
      path,
      AcceptedStateEvidenceAuthority.encoding_projection_fields(),
      "candidate_refresh",
      segments
    )
  end

  def projection_field_alias_issues(%{} = map, path, "accepted_planning_state", segments) do
    projection_field_alias_issues(
      map,
      path,
      AcceptedStateEvidenceAuthority.encoding_projection_fields(),
      "accepted_planning_state",
      segments
    )
  end

  def projection_field_alias_issues(_map, _path, _scope, _segments), do: []

  def projection_field_alias_issues(map, path, fields, scope, segments) do
    Enum.flat_map(fields, fn field ->
      atom_key = Support.atom_for_key(field)

      if not is_nil(atom_key) and Map.has_key?(map, field) and Map.has_key?(map, atom_key) do
        [
          Issue.new(
            "atom_string_alias_collision",
            path <> "." <> field,
            nil,
            Support.sanitize_map_action(scope, segments)
          )
        ]
      else
        []
      end
    end)
  end

  defp identity_claim_issues(entries, path) do
    Enum.flat_map(entries, fn {key, value} ->
      case Support.key_token(key) do
        {:ok, key_name} ->
          child_path = path <> "." <> key_name

          identity_container_issues =
            if key_name in @identity_keys do
              source_identity_issues(value, child_path)
            else
              []
            end

          auth_claim_issues =
            if key_name in @auth_claim_keys and affirmative_authority_claim?(value) do
              [
                Issue.new(
                  "claimed_content_identity_authority",
                  child_path,
                  EvidenceValues.encoded_value(value)
                )
              ]
            else
              []
            end

          identity_container_issues ++ auth_claim_issues

        {:error, _reason} ->
          []
      end
    end)
  end

  @doc false
  def scalar_shape_issues(nil, _path, _projection_action), do: []
  def scalar_shape_issues(value, _path, _projection_action) when is_boolean(value), do: []

  def scalar_shape_issues(value, path, projection_action) when is_float(value) do
    if Bounds.number?(value) do
      []
    else
      [
        Issue.new(
          "unsupported_accepted_state_evidence_value",
          path,
          "invalid_float",
          projection_action
        )
      ]
    end
  end

  def scalar_shape_issues(value, path, projection_action) when is_integer(value) do
    if Bounds.integer?(value) do
      []
    else
      [
        Issue.new(
          "accepted_state_evidence_integer_oversize",
          path,
          "max_safe_integer_exceeded",
          projection_action
        )
      ]
    end
  end

  def scalar_shape_issues(value, path, projection_action) when is_binary(value) do
    case EvidenceValues.bounded_binary(value) do
      {:ok, _value} -> []
      {:error, reason} -> [Issue.new(reason, path, nil, projection_action)]
    end
  end

  def scalar_shape_issues(value, path, projection_action) when is_atom(value) do
    if EvidenceValues.atom_value_token(value) do
      []
    else
      [Issue.new("unsupported_accepted_state_evidence_atom", path, nil, projection_action)]
    end
  end

  def scalar_shape_issues(value, path, projection_action) when is_pid(value),
    do: [Issue.new("unsupported_accepted_state_evidence_value", path, "pid", projection_action)]

  def scalar_shape_issues(value, path, projection_action) when is_reference(value),
    do: [
      Issue.new("unsupported_accepted_state_evidence_value", path, "reference", projection_action)
    ]

  def scalar_shape_issues(value, path, projection_action) when is_function(value),
    do: [
      Issue.new("unsupported_accepted_state_evidence_value", path, "function", projection_action)
    ]

  def scalar_shape_issues(_value, path, projection_action),
    do: [
      Issue.new(
        "unsupported_accepted_state_evidence_value",
        path,
        "unsupported_term",
        projection_action
      )
    ]

  defp source_identity_issues(%{} = identity, path) do
    authority = EvidenceValues.field(identity, "authority")

    authority_issues =
      if affirmative_authority_claim?(authority) do
        [
          Issue.new(
            "claimed_content_identity_authority",
            path <> ".authority",
            EvidenceValues.encoded_value(authority)
          )
        ]
      else
        []
      end

    auth_field_issues =
      @auth_claim_keys
      |> Enum.reject(&(&1 == "authority"))
      |> Enum.flat_map(fn key ->
        case EvidenceValues.fetch_public_field(identity, key) do
          {:ok, value} ->
            if affirmative_authority_claim?(value) do
              [
                Issue.new(
                  "authenticated_source_identity_claim",
                  path <> "." <> key,
                  EvidenceValues.encoded_value(value)
                )
              ]
            else
              []
            end

          _result ->
            []
        end
      end)

    authority_issues ++ auth_field_issues
  end

  defp source_identity_issues(_identity, path),
    do: [Issue.new("invalid_source_identity_shape", path)]

  @doc false
  def affirmative_authority_claim?(value) when value in [nil, false], do: false
  def affirmative_authority_claim?(true), do: true

  def affirmative_authority_claim?(value) do
    case EvidenceValues.normalized_value(value) do
      nil -> false
      "" -> false
      value -> value not in @negative_authority_values
    end
  end

  @doc false
  def put_issue_summary(
        summary,
        issues,
        incoming_review_reasons \\ [],
        encoding_projection_required \\ nil,
        incoming_encoding_projection_paths \\ [],
        incoming_encoding_projection_actions \\ []
      ) do
    issues =
      issues
      |> Enum.filter(&is_map/1)
      |> Enum.uniq()
      |> Enum.sort_by(&{Map.get(&1, "reason"), Map.get(&1, "path"), Map.get(&1, "detail", "")})

    displayed_issues =
      issues
      |> Enum.map(&display_issue/1)
      |> Enum.uniq()
      |> Enum.sort_by(&{Map.get(&1, "reason"), Map.get(&1, "path"), Map.get(&1, "detail", "")})

    review_reasons =
      (Enum.map(issues, &Map.get(&1, "reason")) ++ incoming_review_reasons)
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()
      |> Enum.sort()

    review_required? = issues != [] or review_reasons != []
    issue_count = Bounds.length_of(displayed_issues)

    encoding_projection_actions =
      issues
      |> build_encoding_projection_actions(incoming_encoding_projection_actions)

    encoding_projection_paths =
      issues
      |> Support.accepted_state_encoding_projection_paths(incoming_encoding_projection_paths)

    encoding_projection_required =
      case encoding_projection_required do
        true -> true
        false -> encoding_projection_paths != [] or encoding_projection_actions != []
        _value -> encoding_projection_paths != [] or encoding_projection_actions != []
      end

    summary
    |> Map.put("status", if(review_required?, do: "review_required", else: "clean"))
    |> Map.put("review_required", review_required?)
    |> Map.put("review_reasons", review_reasons)
    |> Map.put("issue_count", issue_count)
    |> Map.put("issues", Enum.take(displayed_issues, @max_issues))
    |> Map.put("omitted_issue_count", max(issue_count - @max_issues, 0))
    |> Map.put("accepted_state_encoding_projection_required", encoding_projection_required)
    |> Map.put("accepted_state_encoding_projection_paths", encoding_projection_paths)
    |> Map.put("build_encoding_projection_actions", encoding_projection_actions)
  end

  defp display_issue(issue), do: Map.delete(issue, "_encoding_projection_action")

  defp build_encoding_projection_actions(issues, incoming_actions) do
    issue_actions =
      Enum.flat_map(issues, fn
        %{"_encoding_projection_action" => action} when is_map(action) -> [action]
        _issue -> []
      end)

    actions =
      (issue_actions ++ incoming_actions)
      |> Enum.filter(&is_map/1)
      |> Enum.uniq()
      |> Enum.sort_by(&Support.projection_action_sort_key/1)

    if Bounds.length_of(actions) > @max_encoding_projection_actions do
      actions
      |> Enum.map(&Map.get(&1, "scope"))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(&Support.safe_project_action/1)
    else
      actions
    end
  end
end
