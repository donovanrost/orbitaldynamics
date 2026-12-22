defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionScan do
  @moduledoc """
  Bounded scan, drop and projection traversal for the refresh-wrapper transaction.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionValues

  @auth_claim_keys ProjectionSpec.auth_claim_keys()
  @identity_keys ProjectionSpec.identity_keys()
  @max_map_entries EvidenceSpec.max_map_entries()
  @max_scan_depth ProjectionSpec.max_scan_depth()
  @max_scan_nodes ProjectionSpec.max_scan_nodes()

  @doc false
  def state_epoch_seconds_segments?([
        "spacecraft_states",
        index,
        "epoch",
        field
      ])
      when field in ["seconds", "femtoseconds"] and is_integer(index),
      do: true

  def state_epoch_seconds_segments?(_segments), do: false

  @doc false
  def accepted_state_evidence_container_segments?([container])
      when container in ["quality", "provenance", "source"],
      do: true

  def accepted_state_evidence_container_segments?(_segments), do: false

  @doc false
  def state_evidence_container_segments?([
        "spacecraft_states",
        index,
        container
      ])
      when is_integer(index) and container in ["quality", "metadata", "provenance", "source"],
      do: true

  def state_evidence_container_segments?(_segments), do: false

  @doc false
  def covariance_matrix_row_segments?([
        "spacecraft_states",
        index,
        container,
        "covariance_matrix_6x6",
        row_index
      ])
      when is_integer(index) and is_integer(row_index) and
             container in ["quality", "metadata", "provenance"],
      do: true

  def covariance_matrix_row_segments?([container, "covariance_matrix_6x6", row_index])
      when is_integer(row_index) and container in ["quality", "provenance", "source"],
      do: true

  def covariance_matrix_row_segments?(_segments), do: false

  @doc false
  def covariance_matrix_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_matrix_6x6")

  @doc false
  def covariance_component_order_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_component_order")

  @doc false
  def covariance_status_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_status")

  @doc false
  def covariance_reference_frame_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_reference_frame")

  @doc false
  def covariance_propagation_status_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_propagation_status")

  @doc false
  def direct_covariance_epoch_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_epoch")

  @doc false
  def covariance_unit_contract_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_unit_contract")

  @doc false
  def covariance_frame_binding_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_frame_binding")

  @doc false
  def covariance_epoch_binding_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_epoch_binding")

  @doc false
  def covariance_numerical_check_segments?(segments),
    do: covariance_field_segments?(segments, "covariance_numerical_check")

  @doc false
  def covariance_epoch_binding_text_segments?([
        "spacecraft_states",
        index,
        container,
        "covariance_epoch_binding",
        field
      ])
      when is_integer(index) and container in ["quality", "metadata", "provenance"] and
             field in ["state_epoch", "covariance_epoch"],
      do: true

  def covariance_epoch_binding_text_segments?([container, "covariance_epoch_binding", field])
      when container in ["quality", "provenance", "source"] and
             field in ["state_epoch", "covariance_epoch"],
      do: true

  def covariance_epoch_binding_text_segments?(_segments), do: false

  @doc false
  def covariance_epoch_binding_seconds_segments?([
        "spacecraft_states",
        index,
        container,
        "covariance_epoch_binding",
        field
      ])
      when field in ["seconds", "femtoseconds"] and is_integer(index) and
             container in ["quality", "metadata", "provenance"],
      do: true

  def covariance_epoch_binding_seconds_segments?([
        container,
        "covariance_epoch_binding",
        field
      ])
      when field in ["seconds", "femtoseconds"] and
             container in ["quality", "provenance", "source"],
      do: true

  def covariance_epoch_binding_seconds_segments?(_segments), do: false

  defp covariance_field_segments?(
         [
           "spacecraft_states",
           index,
           container,
           actual_field
         ],
         expected_field
       )
       when is_integer(index) and container in ["quality", "metadata", "provenance"] do
    actual_field == expected_field
  end

  defp covariance_field_segments?([container, actual_field], expected_field)
       when container in ["quality", "provenance", "source"] do
    actual_field == expected_field
  end

  defp covariance_field_segments?(_segments, _field), do: false

  @doc false
  def identity_container_segments?(segments) do
    case List.last(segments) do
      key when key in @identity_keys -> true
      _key -> false
    end
  end

  @doc false
  def identity_authority_claim_segments?(segments) do
    case Enum.reverse(segments) do
      [key, identity | _rest] when key in @auth_claim_keys and identity in @identity_keys -> true
      _segments -> false
    end
  end

  @doc false
  def authority_claim_segments?(segments) do
    case List.last(segments) do
      key when key in @auth_claim_keys -> true
      _key -> false
    end
  end

  @doc false
  def transaction_enter_node(path, scope, segments, depth, nodes) do
    cond do
      nodes >= @max_scan_nodes ->
        {:overflow, nodes,
         [
           Issue.new(
             "accepted_state_evidence_node_budget_exceeded",
             path,
             "max_scan_nodes_exceeded",
             Support.delete_action(scope, segments)
           )
         ]}

      depth > @max_scan_depth ->
        {:drop, nodes + 1,
         [
           Issue.new(
             "accepted_state_evidence_shape_deep",
             path,
             "max_scan_depth_exceeded",
             Support.delete_action(scope, segments)
           )
         ]}

      true ->
        {:ok, nodes + 1}
    end
  end

  @doc false
  def transaction_drop(reason, path, detail, projection_action, _depth, nodes, stats) do
    if nodes >= @max_scan_nodes do
      {:overflow, nodes,
       [
         Issue.new(
           "accepted_state_evidence_node_budget_exceeded",
           path,
           "max_scan_nodes_exceeded",
           projection_action
         )
       ], stats}
    else
      {:ok, :drop, nodes + 1, [Issue.new(reason, path, detail, projection_action)], stats}
    end
  end

  @doc false
  def transaction_project_entries(
        [],
        _collision_tokens,
        _path,
        _scope,
        _segments,
        _depth,
        nodes,
        issues,
        stats,
        projection
      ) do
    {:ok, projection, nodes, issues, stats}
  end

  def transaction_project_entries(
        [{key, value} | rest],
        collision_tokens,
        path,
        scope,
        segments,
        depth,
        nodes,
        issues,
        stats,
        projection
      ) do
    case Support.key_token(key) do
      {:ok, token} ->
        if MapSet.member?(collision_tokens, token) do
          transaction_project_entries(
            rest,
            collision_tokens,
            path,
            scope,
            segments,
            depth,
            nodes,
            issues,
            stats,
            projection
          )
        else
          child_segments = segments ++ [token]

          case TransactionValues.transaction_value(
                 value,
                 path <> "." <> token,
                 scope,
                 child_segments,
                 depth,
                 nodes,
                 stats
               ) do
            {:ok, :drop, nodes, child_issues, stats} ->
              transaction_project_entries(
                rest,
                collision_tokens,
                path,
                scope,
                segments,
                depth,
                nodes,
                issues ++ child_issues,
                stats,
                projection
              )

            {:ok, projected_value, nodes, child_issues, stats} ->
              transaction_project_entries(
                rest,
                collision_tokens,
                path,
                scope,
                segments,
                depth,
                nodes,
                issues ++ child_issues,
                stats,
                Map.put(projection, token, projected_value)
              )

            {:overflow, nodes, child_issues, stats} ->
              {:overflow, nodes, issues ++ child_issues, stats}
          end
        end

      {:error, _reason} ->
        transaction_project_entries(
          rest,
          collision_tokens,
          path,
          scope,
          segments,
          depth,
          nodes,
          issues,
          stats,
          projection
        )
    end
  end

  @doc false
  def transaction_project_list_items(
        [],
        _path,
        _scope,
        _segments,
        _depth,
        nodes,
        projected_items,
        issues,
        stats,
        _index
      ) do
    {:ok, Enum.reverse(projected_items), nodes, issues, stats}
  end

  def transaction_project_list_items(
        [value | rest],
        path,
        scope,
        segments,
        depth,
        nodes,
        projected_items,
        issues,
        stats,
        index
      ) do
    case TransactionValues.transaction_value(
           value,
           path <> "[#{index}]",
           scope,
           segments ++ [index],
           depth,
           nodes,
           stats
         ) do
      {:ok, :drop, nodes, child_issues, stats} ->
        transaction_project_list_items(
          rest,
          path,
          scope,
          segments,
          depth,
          nodes,
          projected_items,
          issues ++ child_issues,
          stats,
          index + 1
        )

      {:ok, projected_value, nodes, child_issues, stats} ->
        transaction_project_list_items(
          rest,
          path,
          scope,
          segments,
          depth,
          nodes,
          [projected_value | projected_items],
          issues ++ child_issues,
          stats,
          index + 1
        )

      {:overflow, nodes, child_issues, stats} ->
        {:overflow, nodes, issues ++ child_issues, stats}
    end
  end

  @doc false
  def transaction_scan_unretained_entries(
        map,
        entries,
        fields,
        path,
        scope,
        segments,
        depth,
        nodes,
        issues,
        stats
      ) do
    if map_size(map) > @max_map_entries do
      {:ok, nodes, issues, stats}
    else
      retained_fields = MapSet.new(fields)

      entries =
        Enum.reject(entries, fn {key, _value} ->
          case Support.key_token(key) do
            {:ok, key_name} -> MapSet.member?(retained_fields, key_name)
            {:error, _reason} -> true
          end
        end)

      transaction_scan_entry_values(entries, path, scope, segments, depth, nodes, issues, stats)
    end
  end

  @doc false
  def transaction_scan_entry_values([], _path, _scope, _segments, _depth, nodes, issues, stats),
    do: {:ok, nodes, issues, stats}

  def transaction_scan_entry_values(
        [{key, value} | rest],
        path,
        scope,
        segments,
        depth,
        nodes,
        issues,
        stats
      ) do
    case Support.key_token(key) do
      {:ok, key_name} ->
        case TransactionValues.transaction_value(
               value,
               path <> "." <> key_name,
               scope,
               segments ++ [key_name],
               depth,
               nodes,
               stats
             ) do
          {:ok, _projection, nodes, child_issues, stats} ->
            transaction_scan_entry_values(
              rest,
              path,
              scope,
              segments,
              depth,
              nodes,
              issues ++ child_issues,
              stats
            )

          {:overflow, nodes, child_issues, stats} ->
            {:overflow, nodes, issues ++ child_issues, stats}
        end

      {:error, _reason} ->
        transaction_scan_entry_values(rest, path, scope, segments, depth, nodes, issues, stats)
    end
  end

  @doc false
  def transaction_scan_list_values(
        [],
        _path,
        _scope,
        _segments,
        _depth,
        nodes,
        issues,
        stats,
        _index
      ),
      do: {:ok, nodes, issues, stats}

  def transaction_scan_list_values(
        [value | rest],
        path,
        scope,
        segments,
        depth,
        nodes,
        issues,
        stats,
        index
      ) do
    case TransactionValues.transaction_value(
           value,
           path <> "[#{index}]",
           scope,
           segments ++ [index],
           depth,
           nodes,
           stats
         ) do
      {:ok, _projection, nodes, child_issues, stats} ->
        transaction_scan_list_values(
          rest,
          path,
          scope,
          segments,
          depth,
          nodes,
          issues ++ child_issues,
          stats,
          index + 1
        )

      {:overflow, nodes, child_issues, stats} ->
        {:overflow, nodes, issues ++ child_issues, stats}
    end
  end

  @doc false
  def transaction_child_scope("candidate_refresh", "accepted_planning_state"),
    do: "accepted_planning_state"

  def transaction_child_scope(scope, _field), do: scope

  @doc false
  def transaction_child_segments("candidate_refresh", _segments, "accepted_planning_state"),
    do: []

  def transaction_child_segments(_scope, segments, field), do: segments ++ [field]

  @doc false
  def transaction_child_path(_path, "candidate_refresh", "accepted_planning_state"),
    do: "$.accepted_planning_state"

  def transaction_child_path(path, _scope, field), do: path <> "." <> field

  @doc false
  def projection_alias_collision_tokens(entries) do
    entries
    |> Enum.reduce(%{}, fn {key, _value}, acc ->
      case Support.alias_key_token(key) do
        {:ok, token} ->
          Map.update(acc, token, [Bounds.key_form(key)], &[Bounds.key_form(key) | &1])

        {:error, _reason} ->
          acc
      end
    end)
    |> Enum.reduce(MapSet.new(), fn {token, forms}, acc ->
      if :atom in forms and :string in forms do
        MapSet.put(acc, token)
      else
        acc
      end
    end)
  end
end
