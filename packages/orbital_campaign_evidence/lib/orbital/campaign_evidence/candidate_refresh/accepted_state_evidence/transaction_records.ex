defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionRecords do
  @moduledoc """
  Records covariance and state evidence while the refresh-wrapper transaction walks a value.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionScan
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionValues

  @accepted_state_projection_fields ProjectionSpec.accepted_state_projection_fields()
  @covariance_fields EvidenceSpec.covariance_fields()
  @max_scan_nodes ProjectionSpec.max_scan_nodes()

  @doc false
  def transaction_accumulate_map_semantics(stats, _map, scope, segments),
    do: transaction_accumulate_semantic(stats, {:map, :present}, scope, segments)

  @doc false
  def transaction_accumulate_list_semantics(stats, {:ok, items}, scope, segments),
    do:
      transaction_accumulate_semantic(
        stats,
        {:list, :ok, Bounds.length_of(items)},
        scope,
        segments
      )

  def transaction_accumulate_list_semantics(stats, {:oversize, items}, scope, segments),
    do:
      transaction_accumulate_semantic(
        stats,
        {:list, :oversize, Bounds.length_of(items)},
        scope,
        segments
      )

  def transaction_accumulate_list_semantics(stats, {:improper, items}, scope, segments),
    do:
      transaction_accumulate_semantic(
        stats,
        {:list, :improper, Bounds.length_of(items)},
        scope,
        segments
      )

  @doc false
  def transaction_accumulate_scalar_semantics(stats, value, scope, segments),
    do: transaction_accumulate_semantic(stats, {:scalar, value}, scope, segments)

  defp transaction_accumulate_semantic(stats, event, "accepted_planning_state", segments) do
    stats
    |> transaction_record_state_scalar(event, segments)
    |> transaction_record_covariance_event(event, segments)
  end

  defp transaction_accumulate_semantic(stats, _event, _scope, _segments), do: stats

  defp transaction_record_state_scalar(stats, event, ["spacecraft_states", index, "frame"])
       when is_integer(index) do
    transaction_update_state(stats, index, fn state ->
      case event do
        {:scalar, value} -> Map.put(state, :frame, transaction_scalar_record(value))
        _event -> state
      end
    end)
  end

  defp transaction_record_state_scalar(
         stats,
         event,
         ["spacecraft_states", index, "epoch", field]
       )
       when is_integer(index) and field in ["seconds", "femtoseconds"] do
    transaction_update_state(stats, index, fn state ->
      Map.put(state, {:epoch, field}, transaction_epoch_seconds_record(event))
    end)
  end

  defp transaction_record_state_scalar(stats, _event, _segments), do: stats

  defp transaction_record_covariance_event(stats, event, segments) do
    case transaction_covariance_context(segments) do
      {:state, index, container_name, rest} ->
        transaction_update_state_container(stats, index, container_name, fn container ->
          transaction_update_covariance_container(container, rest, event)
        end)

      {:top_level, container_name, rest} ->
        transaction_update_top_level_container(stats, container_name, fn container ->
          transaction_update_covariance_container(container, rest, event)
        end)

      nil ->
        stats
    end
  end

  defp transaction_covariance_context(["spacecraft_states", index, container | rest])
       when is_integer(index) and container in ["quality", "metadata", "provenance"],
       do: {:state, index, container, rest}

  defp transaction_covariance_context([container | rest])
       when container in ["quality", "provenance", "source"],
       do: {:top_level, container, rest}

  defp transaction_covariance_context(_segments), do: nil

  defp transaction_update_covariance_container(container, [], _event), do: container

  defp transaction_update_covariance_container(container, [field], event) do
    container = transaction_mark_covariance_evidence(container, field, event)

    case field do
      "covariance_reference_frame" ->
        transaction_put_field_record(container, field, event)

      "covariance_epoch" ->
        transaction_put_field_record(container, field, event)

      "covariance_status" ->
        transaction_put_field_record(container, field, event)

      "covariance_component_order" ->
        transaction_put_component_order(container, event)

      "covariance_matrix_6x6" ->
        transaction_put_matrix(container, event)

      "covariance_unit_contract" ->
        transaction_put_nested_record(container, :unit_contract, event)

      "covariance_frame_binding" ->
        transaction_put_nested_record(container, :frame_binding, event)

      "covariance_epoch_binding" ->
        transaction_put_nested_record(container, :epoch_binding, event)

      "covariance_numerical_check" ->
        transaction_put_nested_record(container, :numerical_check, event)

      "covariance_propagation_status" ->
        transaction_put_field_record(container, field, event)

      _field ->
        container
    end
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_component_order", index],
         {:scalar, value}
       )
       when is_integer(index) do
    transaction_update_component_order(container, [:component_order], index, value)
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_matrix_6x6", row_index],
         event
       )
       when is_integer(row_index) do
    transaction_update_matrix_row(container, row_index, event)
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_matrix_6x6", row_index, column_index],
         {:scalar, value}
       )
       when is_integer(row_index) and is_integer(column_index) do
    transaction_update_matrix_value(container, row_index, column_index, value)
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_unit_contract", "component_order"],
         event
       ) do
    transaction_update_nested_component_order(container, :unit_contract, event)
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_unit_contract", "component_order", index],
         {:scalar, value}
       )
       when is_integer(index) do
    transaction_update_nested_component_order_item(container, :unit_contract, index, value)
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_unit_contract", field],
         {:scalar, value}
       ) do
    transaction_put_nested_member(
      container,
      :unit_contract,
      field,
      transaction_scalar_record(value)
    )
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_frame_binding", field],
         {:scalar, value}
       ) do
    transaction_put_nested_member(
      container,
      :frame_binding,
      field,
      transaction_scalar_record(value)
    )
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_epoch_binding", field],
         {:scalar, value}
       ) do
    transaction_put_nested_member(
      container,
      :epoch_binding,
      field,
      transaction_scalar_record(value)
    )
  end

  defp transaction_update_covariance_container(
         container,
         ["covariance_numerical_check", field],
         {:scalar, value}
       ) do
    transaction_put_nested_member(
      container,
      :numerical_check,
      field,
      transaction_scalar_record(value)
    )
  end

  defp transaction_update_covariance_container(container, _rest, _event), do: container

  defp transaction_mark_covariance_evidence(container, field, event) do
    if field in @covariance_fields and transaction_covariance_evidence_present?(field, event) do
      Map.put(container, :evidence_present?, true)
    else
      container
    end
  end

  defp transaction_covariance_evidence_present?("covariance_status", {:scalar, value}) do
    EvidenceValues.normalized_value(value) not in [nil, "", "not_present"]
  end

  defp transaction_covariance_evidence_present?(_field, {:scalar, value})
       when value in [nil, ""],
       do: false

  defp transaction_covariance_evidence_present?(_field, {:scalar, _value}), do: true
  defp transaction_covariance_evidence_present?(_field, {:map, :present}), do: true
  defp transaction_covariance_evidence_present?(_field, {:list, _shape, _count}), do: true

  defp transaction_put_field_record(container, field, {:scalar, value}) do
    fields = Map.put(Map.get(container, :fields, %{}), field, transaction_scalar_record(value))
    Map.put(container, :fields, fields)
  end

  defp transaction_put_field_record(container, field, event) do
    fields = Map.put(Map.get(container, :fields, %{}), field, transaction_event_record(event))
    Map.put(container, :fields, fields)
  end

  defp transaction_put_component_order(container, {:list, shape, count}) do
    Map.put(container, :component_order, %{present?: true, shape: shape, count: count, items: %{}})
  end

  defp transaction_put_component_order(container, event) do
    Map.put(container, :component_order, transaction_event_record(event))
  end

  defp transaction_update_component_order(container, [order_key], index, value) do
    order =
      container
      |> Map.get(order_key, %{present?: true, shape: :ok, count: nil, items: %{}})
      |> Map.update(:items, %{index => EvidenceValues.exact_bounded_text(value)}, fn items ->
        Map.put(items, index, EvidenceValues.exact_bounded_text(value))
      end)

    Map.put(container, order_key, order)
  end

  defp transaction_put_matrix(container, {:list, shape, count}) do
    Map.put(container, :matrix, %{present?: true, shape: shape, outer_count: count, rows: %{}})
  end

  defp transaction_put_matrix(container, event) do
    Map.put(container, :matrix, transaction_event_record(event))
  end

  defp transaction_update_matrix_row(container, row_index, {:list, shape, count}) do
    matrix =
      Map.get(container, :matrix, %{present?: true, shape: :ok, outer_count: nil, rows: %{}})

    rows = Map.get(matrix, :rows, %{})
    row = Map.merge(Map.get(rows, row_index, %{}), %{shape: shape, count: count})

    matrix =
      matrix
      |> Map.put(:present?, true)
      |> Map.put(:rows, Map.put(rows, row_index, row))

    Map.put(container, :matrix, matrix)
  end

  defp transaction_update_matrix_row(container, row_index, event) do
    matrix =
      Map.get(container, :matrix, %{present?: true, shape: :ok, outer_count: nil, rows: %{}})

    rows = Map.get(matrix, :rows, %{})
    row = Map.merge(Map.get(rows, row_index, %{}), transaction_event_record(event))

    matrix =
      matrix
      |> Map.put(:present?, true)
      |> Map.put(:rows, Map.put(rows, row_index, row))

    Map.put(container, :matrix, matrix)
  end

  defp transaction_update_matrix_value(container, row_index, column_index, value) do
    matrix =
      Map.get(container, :matrix, %{present?: true, shape: :ok, outer_count: nil, rows: %{}})

    rows = Map.get(matrix, :rows, %{})
    row = Map.get(rows, row_index, %{values: %{}})

    marker =
      if is_number(value) and Bounds.number?(value) do
        :number
      else
        :invalid
      end

    row = Map.update(row, :values, %{column_index => marker}, &Map.put(&1, column_index, marker))
    matrix = matrix |> Map.put(:present?, true) |> Map.put(:rows, Map.put(rows, row_index, row))
    Map.put(container, :matrix, matrix)
  end

  defp transaction_put_nested_record(container, nested_key, {:map, :present}) do
    Map.put(container, nested_key, Map.put(Map.get(container, nested_key, %{}), :present?, true))
  end

  defp transaction_put_nested_record(container, nested_key, {:scalar, nil})
       when nested_key in [:unit_contract, :frame_binding, :epoch_binding] do
    container
  end

  defp transaction_put_nested_record(container, nested_key, event) do
    Map.put(container, nested_key, transaction_event_record(event))
  end

  defp transaction_put_nested_member(container, nested_key, field, record) do
    nested =
      container
      |> Map.get(nested_key, %{present?: true, members: %{}})
      |> Map.put(:present?, true)
      |> Map.update(:members, %{field => record}, fn members ->
        Map.put(members, field, record)
      end)

    Map.put(container, nested_key, nested)
  end

  defp transaction_update_nested_component_order(container, nested_key, {:list, shape, count}) do
    nested =
      container
      |> Map.get(nested_key, %{present?: true, members: %{}})
      |> Map.put(:present?, true)
      |> Map.put(:component_order, %{present?: true, shape: shape, count: count, items: %{}})

    Map.put(container, nested_key, nested)
  end

  defp transaction_update_nested_component_order(container, nested_key, event) do
    nested =
      container
      |> Map.get(nested_key, %{present?: true, members: %{}})
      |> Map.put(:present?, true)
      |> Map.put(:component_order, transaction_event_record(event))

    Map.put(container, nested_key, nested)
  end

  defp transaction_update_nested_component_order_item(container, nested_key, index, value) do
    nested =
      container
      |> Map.get(nested_key, %{present?: true, members: %{}})
      |> Map.put(:present?, true)

    order =
      nested
      |> Map.get(:component_order, %{present?: true, shape: :ok, count: nil, items: %{}})
      |> Map.update(:items, %{index => EvidenceValues.exact_bounded_text(value)}, fn items ->
        Map.put(items, index, EvidenceValues.exact_bounded_text(value))
      end)

    Map.put(container, nested_key, Map.put(nested, :component_order, order))
  end

  defp transaction_event_record({:map, :present}), do: %{present?: true, kind: :map}

  defp transaction_event_record({:list, shape, count}),
    do: %{present?: true, kind: :list, shape: shape, count: count}

  defp transaction_event_record({:scalar, value}), do: transaction_scalar_record(value)

  defp transaction_scalar_record(value) do
    %{
      present?: true,
      kind: :scalar,
      text: EvidenceValues.exact_bounded_text(value),
      binary_text: EvidenceValues.nonempty_binary_text(value),
      invalid_text_detail: EvidenceValues.invalid_text_detail(value),
      normalized: EvidenceValues.normalized_value(value),
      boolean: if(is_boolean(value), do: value, else: nil),
      number: transaction_number_value(value),
      empty?: value in [nil, ""],
      detail: EvidenceValues.encoded_value(value)
    }
  end

  defp transaction_number_value(value) when is_number(value) do
    if Bounds.number?(value), do: value, else: nil
  end

  defp transaction_number_value(_value), do: nil

  defp transaction_epoch_seconds_record({:scalar, value}) when is_integer(value) do
    if Bounds.integer?(value), do: %{status: :present, value: value}, else: %{status: :invalid}
  end

  defp transaction_epoch_seconds_record({:scalar, value}) when is_float(value) do
    if Bounds.number?(value), do: %{status: :present, value: value}, else: %{status: :invalid}
  end

  defp transaction_epoch_seconds_record({_kind, _shape, _count}), do: %{status: :invalid}
  defp transaction_epoch_seconds_record(_event), do: %{status: :invalid}

  @doc false
  def transaction_field_record(%{} = container, key),
    do: container |> Map.get(:fields, %{}) |> Map.get(key)

  def transaction_field_record(_container, _key), do: nil

  @doc false
  def transaction_member_record(%{} = record, key),
    do: record |> Map.get(:members, %{}) |> Map.get(key)

  def transaction_member_record(_record, _key), do: nil

  @doc false
  def transaction_empty_covariance_container do
    %{
      evidence_present?: false,
      fields: %{},
      matrix: %{},
      component_order: %{},
      unit_contract: %{},
      frame_binding: %{},
      epoch_binding: %{},
      numerical_check: %{}
    }
  end

  @doc false
  def transaction_default_state do
    %{
      frame: nil,
      epoch_seconds: %{status: :missing},
      containers: %{}
    }
  end

  defp transaction_update_state(stats, index, fun) do
    states = Map.get(stats, :states, %{})
    state = fun.(Map.get(states, index, transaction_default_state()))
    Map.put(stats, :states, Map.put(states, index, state))
  end

  defp transaction_update_state_container(stats, index, container_name, fun) do
    transaction_update_state(stats, index, fn state ->
      containers = Map.get(state, :containers, %{})

      container =
        fun.(Map.get(containers, container_name, transaction_empty_covariance_container()))

      Map.put(state, :containers, Map.put(containers, container_name, container))
    end)
  end

  defp transaction_update_top_level_container(stats, container_name, fun) do
    containers = Map.get(stats, :top_level_covariance, %{})

    container =
      fun.(Map.get(containers, container_name, transaction_empty_covariance_container()))

    Map.put(stats, :top_level_covariance, Map.put(containers, container_name, container))
  end

  @doc false
  def transaction_known_map(%{} = map, fields, path, scope, segments, depth, nodes, stats) do
    case TransactionScan.transaction_enter_node(path, scope, segments, depth, nodes) do
      {:ok, nodes} ->
        entries = Support.bounded_entries(map)
        collision_tokens = TransactionScan.projection_alias_collision_tokens(entries)

        own_issues =
          Preflight.map_size_issue(map, path, Support.safe_project_action(scope)) ++
            Preflight.key_shape_issues(
              entries,
              path,
              Support.sanitize_map_action(scope, segments)
            ) ++
            Preflight.projection_field_alias_issues(map, path, scope, segments) ++
            Preflight.alias_collision_issues(
              entries,
              path,
              Support.sanitize_map_action(scope, segments)
            )

        with {:ok, projection, nodes, issues, stats} <-
               transaction_known_fields(
                 fields,
                 map,
                 path,
                 scope,
                 segments,
                 depth + 1,
                 nodes,
                 own_issues,
                 stats,
                 collision_tokens,
                 %{}
               ),
             {:ok, nodes, issues, stats} <-
               TransactionScan.transaction_scan_unretained_entries(
                 map,
                 entries,
                 fields,
                 path,
                 scope,
                 segments,
                 depth + 1,
                 nodes,
                 issues,
                 stats
               ) do
          {:ok, projection, nodes, issues, stats}
        else
          {:overflow, nodes, issues, stats} -> {:overflow, nodes, issues, stats}
        end

      {:drop, nodes, issues} ->
        {:ok, :drop, nodes, issues, stats}

      {:overflow, nodes, issues} ->
        {:overflow, nodes, issues, stats}
    end
  end

  defp transaction_known_fields(
         [],
         _map,
         _path,
         _scope,
         _segments,
         _depth,
         nodes,
         issues,
         stats,
         _collision_tokens,
         projection
       ) do
    {:ok, projection, nodes, issues, stats}
  end

  defp transaction_known_fields(
         [field | rest],
         map,
         path,
         scope,
         segments,
         depth,
         nodes,
         issues,
         stats,
         collision_tokens,
         projection
       ) do
    cond do
      MapSet.member?(collision_tokens, field) ->
        transaction_known_fields(
          rest,
          map,
          path,
          scope,
          segments,
          depth,
          nodes,
          issues,
          stats,
          collision_tokens,
          projection
        )

      true ->
        case EvidenceValues.fetch_public_field(map, field) do
          {:ok, value} ->
            child_scope = TransactionScan.transaction_child_scope(scope, field)
            child_segments = TransactionScan.transaction_child_segments(scope, segments, field)
            child_path = TransactionScan.transaction_child_path(path, scope, field)

            if nodes >= @max_scan_nodes do
              {:overflow, nodes,
               [
                 Issue.new(
                   "accepted_state_evidence_node_budget_exceeded",
                   child_path,
                   "max_scan_nodes_exceeded",
                   Support.delete_action(child_scope, child_segments)
                 )
                 | issues
               ], stats}
            else
              case transaction_known_field(
                     field,
                     value,
                     child_path,
                     child_scope,
                     child_segments,
                     depth,
                     nodes,
                     stats
                   ) do
                {:ok, :drop, nodes, child_issues, stats} ->
                  transaction_known_fields(
                    rest,
                    map,
                    path,
                    scope,
                    segments,
                    depth,
                    nodes,
                    issues ++ child_issues,
                    stats,
                    collision_tokens,
                    projection
                  )

                {:ok, projected_value, nodes, child_issues, stats} ->
                  transaction_known_fields(
                    rest,
                    map,
                    path,
                    scope,
                    segments,
                    depth,
                    nodes,
                    issues ++ child_issues,
                    stats,
                    collision_tokens,
                    Map.put(projection, field, projected_value)
                  )

                {:overflow, nodes, child_issues, stats} ->
                  {:overflow, nodes, issues ++ child_issues, stats}
              end
            end

          _result ->
            transaction_known_fields(
              rest,
              map,
              path,
              scope,
              segments,
              depth,
              nodes,
              issues,
              stats,
              collision_tokens,
              projection
            )
        end
    end
  end

  defp transaction_known_field(
         "accepted_planning_state",
         %{} = accepted_state,
         _path,
         _scope,
         _segments,
         depth,
         nodes,
         stats
       ) do
    case transaction_known_map(
           accepted_state,
           @accepted_state_projection_fields,
           "$.accepted_planning_state",
           "accepted_planning_state",
           [],
           depth,
           nodes,
           stats
         ) do
      {:ok, projection, nodes, issues, stats} ->
        {:ok, projection, nodes, issues, stats}

      {:overflow, nodes, issues, stats} ->
        {:overflow, nodes, issues, stats}
    end
  end

  defp transaction_known_field(
         "accepted_planning_state",
         _accepted_state,
         _path,
         _scope,
         _segments,
         depth,
         nodes,
         stats
       ) do
    TransactionScan.transaction_drop(
      "invalid_accepted_state_shape",
      "$.candidate_refresh.accepted_planning_state",
      nil,
      Support.projection_action("candidate_refresh", "delete", ["accepted_planning_state"]),
      depth,
      nodes,
      stats
    )
  end

  defp transaction_known_field(
         "spacecraft_states",
         values,
         path,
         "accepted_planning_state",
         segments,
         depth,
         nodes,
         stats
       ) do
    TransactionValues.transaction_spacecraft_states(values, path, segments, depth, nodes, stats)
  end

  defp transaction_known_field(
         "maneuver_execution_deltas",
         values,
         path,
         "accepted_planning_state",
         segments,
         depth,
         nodes,
         stats
       ) do
    TransactionValues.transaction_maneuver_execution_deltas(
      values,
      path,
      segments,
      depth,
      nodes,
      stats
    )
  end

  defp transaction_known_field(_field, value, path, scope, segments, depth, nodes, stats),
    do: TransactionValues.transaction_value(value, path, scope, segments, depth, nodes, stats)
end
