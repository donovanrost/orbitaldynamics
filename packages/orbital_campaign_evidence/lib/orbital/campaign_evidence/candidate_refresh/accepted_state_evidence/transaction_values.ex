defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionValues do
  @moduledoc """
  Known-field and value projection for the refresh-wrapper transaction.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.CovarianceRules
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionRecords
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionScan

  @max_list_entries EvidenceSpec.max_list_entries()
  @max_map_entries EvidenceSpec.max_map_entries()
  @max_scan_depth ProjectionSpec.max_scan_depth()
  @max_scan_nodes ProjectionSpec.max_scan_nodes()
  @max_spacecraft_states ProjectionSpec.max_spacecraft_states()

  @doc false
  def transaction_spacecraft_states(values, path, segments, depth, nodes, stats)
      when is_list(values) do
    case TransactionScan.transaction_enter_node(
           path,
           "accepted_planning_state",
           segments,
           depth,
           nodes
         ) do
      {:ok, nodes} ->
        case Bounds.list_items(values, @max_spacecraft_states) do
          {:ok, items} ->
            transaction_spacecraft_state_items(items, depth + 1, nodes, [], [], stats, 0)

          {:oversize, _items} ->
            {:ok, :drop, nodes,
             [
               Issue.new(
                 "accepted_state_spacecraft_states_oversize",
                 path,
                 "max_spacecraft_states_exceeded",
                 Support.delete_action("accepted_planning_state", ["spacecraft_states"])
               )
             ], stats}

          {:improper, _items} ->
            {:ok, :drop, nodes,
             [
               Issue.new(
                 "invalid_spacecraft_states_shape",
                 path,
                 nil,
                 Support.delete_action("accepted_planning_state", ["spacecraft_states"])
               )
             ], stats}
        end

      {:drop, nodes, issues} ->
        {:ok, :drop, nodes, issues, stats}

      {:overflow, nodes, issues} ->
        {:overflow, nodes, issues, stats}
    end
  end

  def transaction_spacecraft_states(nil, path, _segments, depth, nodes, stats) do
    TransactionScan.transaction_drop(
      "invalid_spacecraft_states_shape",
      path,
      "nil",
      Support.delete_action("accepted_planning_state", ["spacecraft_states"]),
      depth,
      nodes,
      stats
    )
  end

  def transaction_spacecraft_states(values, path, _segments, depth, nodes, stats) do
    TransactionScan.transaction_drop(
      "invalid_spacecraft_states_shape",
      path,
      EvidenceValues.encoded_value(values),
      Support.delete_action("accepted_planning_state", ["spacecraft_states"]),
      depth,
      nodes,
      stats
    )
  end

  defp transaction_spacecraft_state_items(
         [],
         _depth,
         nodes,
         projected_items,
         issues,
         stats,
         _index
       ) do
    {:ok, Enum.reverse(projected_items), nodes, issues, stats}
  end

  defp transaction_spacecraft_state_items(
         [state | rest],
         depth,
         nodes,
         projected_items,
         issues,
         stats,
         index
       ) do
    state_path = "$.accepted_planning_state.spacecraft_states[#{index}]"
    state_segments = ["spacecraft_states", index]

    stats = Map.update!(stats, :spacecraft_state_count, &(&1 + 1))

    case transaction_value(
           state,
           state_path,
           "accepted_planning_state",
           state_segments,
           depth,
           nodes,
           stats
         ) do
      {:ok, %{} = projected_state, nodes, projection_issues, stats} ->
        transaction_spacecraft_state_items(
          rest,
          depth,
          nodes,
          [projected_state | projected_items],
          issues ++ projection_issues,
          stats,
          index + 1
        )

      {:ok, _projected_state, nodes, projection_issues, stats} ->
        transaction_spacecraft_state_items(
          rest,
          depth,
          nodes,
          projected_items,
          issues ++
            projection_issues ++
            [Issue.new("invalid_spacecraft_state_shape", state_path)],
          stats,
          index + 1
        )

      {:overflow, nodes, projection_issues, stats} ->
        {:overflow, nodes, issues ++ projection_issues, stats}
    end
  end

  @doc false
  def transaction_maneuver_execution_deltas(values, path, segments, depth, nodes, stats)
      when is_list(values) do
    case TransactionScan.transaction_enter_node(
           path,
           "accepted_planning_state",
           segments,
           depth,
           nodes
         ) do
      {:ok, nodes} ->
        case Bounds.list_items(values, @max_list_entries) do
          {:ok, items} ->
            TransactionScan.transaction_project_list_items(
              items,
              path,
              "accepted_planning_state",
              segments,
              depth + 1,
              nodes,
              [],
              [],
              stats,
              0
            )

          {:oversize, _items} ->
            {:ok, :drop, nodes,
             [
               Issue.new(
                 "accepted_state_maneuver_execution_deltas_oversize",
                 path,
                 "max_maneuver_execution_deltas_exceeded",
                 Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
               )
             ], stats}

          {:improper, _items} ->
            {:ok, :drop, nodes,
             [
               Issue.new(
                 "invalid_maneuver_execution_deltas_shape",
                 path,
                 nil,
                 Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"])
               )
             ], stats}
        end

      {:drop, nodes, issues} ->
        {:ok, :drop, nodes, issues, stats}

      {:overflow, nodes, issues} ->
        {:overflow, nodes, issues, stats}
    end
  end

  def transaction_maneuver_execution_deltas(nil, path, _segments, depth, nodes, stats) do
    TransactionScan.transaction_drop(
      "invalid_maneuver_execution_deltas_shape",
      path,
      "nil",
      Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"]),
      depth,
      nodes,
      stats
    )
  end

  def transaction_maneuver_execution_deltas(values, path, _segments, depth, nodes, stats) do
    TransactionScan.transaction_drop(
      "invalid_maneuver_execution_deltas_shape",
      path,
      EvidenceValues.encoded_value(values),
      Support.delete_action("accepted_planning_state", ["maneuver_execution_deltas"]),
      depth,
      nodes,
      stats
    )
  end

  @doc false
  def transaction_value(value, path, scope, segments, depth, nodes, stats) do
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
         ], stats}

      depth > @max_scan_depth ->
        {:ok, :drop, nodes + 1,
         [
           Issue.new(
             "accepted_state_evidence_shape_deep",
             path,
             "max_scan_depth_exceeded",
             Support.delete_action(scope, segments)
           )
         ], stats}

      is_map(value) ->
        transaction_map_value(value, path, scope, segments, depth, nodes, stats)

      is_list(value) ->
        transaction_list_value(value, path, scope, segments, depth, nodes, stats)

      true ->
        transaction_scalar_value(value, path, scope, segments, nodes, stats)
    end
  end

  defp transaction_map_value(%{} = map, path, scope, segments, depth, nodes, stats) do
    case TransactionScan.transaction_enter_node(path, scope, segments, depth, nodes) do
      {:ok, nodes} ->
        entries = Support.bounded_entries(map)
        collision_tokens = TransactionScan.projection_alias_collision_tokens(entries)
        semantic_issues = transaction_path_semantic_issues(map, path, scope, segments)

        stats =
          TransactionRecords.transaction_accumulate_map_semantics(stats, map, scope, segments)

        own_issues =
          semantic_issues ++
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

        if map_size(map) > @max_map_entries do
          case TransactionScan.transaction_scan_entry_values(
                 entries,
                 path,
                 scope,
                 segments,
                 depth + 1,
                 nodes,
                 own_issues,
                 stats
               ) do
            {:ok, nodes, issues, stats} -> {:ok, :drop, nodes, issues, stats}
            {:overflow, nodes, issues, stats} -> {:overflow, nodes, issues, stats}
          end
        else
          TransactionScan.transaction_project_entries(
            entries,
            collision_tokens,
            path,
            scope,
            segments,
            depth + 1,
            nodes,
            own_issues,
            stats,
            %{}
          )
          |> transaction_maybe_drop_semantic_projection(semantic_issues)
        end

      {:drop, nodes, issues} ->
        {:ok, :drop, nodes, issues, stats}

      {:overflow, nodes, issues} ->
        {:overflow, nodes, issues, stats}
    end
  end

  defp transaction_list_value(values, path, scope, segments, depth, nodes, stats) do
    case TransactionScan.transaction_enter_node(path, scope, segments, depth, nodes) do
      {:ok, nodes} ->
        semantic_issues = transaction_path_semantic_issues(values, path, scope, segments)

        case Bounds.list_items(values, @max_list_entries) do
          {:ok, items} ->
            stats =
              TransactionRecords.transaction_accumulate_list_semantics(
                stats,
                {:ok, items},
                scope,
                segments
              )

            TransactionScan.transaction_project_list_items(
              items,
              path,
              scope,
              segments,
              depth + 1,
              nodes,
              [],
              semantic_issues,
              stats,
              0
            )
            |> transaction_maybe_drop_semantic_projection(semantic_issues)

          {:oversize, items} ->
            stats =
              TransactionRecords.transaction_accumulate_list_semantics(
                stats,
                {:oversize, items},
                scope,
                segments
              )

            issues =
              semantic_issues ++
                [
                  Issue.new(
                    "accepted_state_evidence_shape_oversize",
                    path,
                    "max_list_entries_exceeded",
                    Support.delete_action(scope, segments)
                  )
                ]

            case TransactionScan.transaction_scan_list_values(
                   items,
                   path,
                   scope,
                   segments,
                   depth + 1,
                   nodes,
                   issues,
                   stats,
                   0
                 ) do
              {:ok, nodes, issues, stats} -> {:ok, :drop, nodes, issues, stats}
              {:overflow, nodes, issues, stats} -> {:overflow, nodes, issues, stats}
            end

          {:improper, items} ->
            stats =
              TransactionRecords.transaction_accumulate_list_semantics(
                stats,
                {:improper, items},
                scope,
                segments
              )

            issues =
              semantic_issues ++
                [
                  Issue.new(
                    "accepted_state_evidence_improper_list_shape",
                    path,
                    nil,
                    Support.delete_action(scope, segments)
                  )
                ]

            case TransactionScan.transaction_scan_list_values(
                   items,
                   path,
                   scope,
                   segments,
                   depth + 1,
                   nodes,
                   issues,
                   stats,
                   0
                 ) do
              {:ok, nodes, issues, stats} -> {:ok, :drop, nodes, issues, stats}
              {:overflow, nodes, issues, stats} -> {:overflow, nodes, issues, stats}
            end
        end

      {:drop, nodes, issues} ->
        {:ok, :drop, nodes, issues, stats}

      {:overflow, nodes, issues} ->
        {:overflow, nodes, issues, stats}
    end
  end

  # Planning inputs accept atom-valued identifiers and enums. Their own typed
  # validators must still see invalid values so they can retain review evidence.
  # Accepted-state evidence keeps its stricter, closed atom vocabulary.
  defp transaction_scalar_value(value, path, "candidate_refresh", segments, nodes, stats)
       when is_atom(value) and not is_boolean(value) and not is_nil(value) do
    transaction_scalar_value(
      Atom.to_string(value),
      path,
      "candidate_refresh",
      segments,
      nodes,
      stats
    )
  end

  defp transaction_scalar_value(value, path, scope, segments, nodes, stats) do
    issues =
      Preflight.scalar_shape_issues(value, path, Support.delete_action(scope, segments)) ++
        transaction_path_semantic_issues(value, path, scope, segments)

    stats =
      TransactionRecords.transaction_accumulate_scalar_semantics(stats, value, scope, segments)

    case transaction_scalar_projection(value, issues) do
      {:ok, projected} -> {:ok, projected, nodes + 1, issues, stats}
      :drop -> {:ok, :drop, nodes + 1, issues, stats}
    end
  end

  defp transaction_scalar_projection(value, []) when is_binary(value) do
    case EvidenceValues.bounded_binary(value) do
      {:ok, value} -> {:ok, value}
      {:error, _reason} -> :drop
    end
  end

  defp transaction_scalar_projection(value, []) when is_integer(value) do
    if Bounds.integer?(value), do: {:ok, value}, else: :drop
  end

  defp transaction_scalar_projection(value, []) when is_float(value) do
    if Bounds.number?(value), do: {:ok, value}, else: :drop
  end

  defp transaction_scalar_projection(value, []) when is_boolean(value) or is_nil(value),
    do: {:ok, value}

  defp transaction_scalar_projection(value, []) when is_atom(value) do
    case EvidenceValues.atom_value_token(value) do
      nil -> :drop
      token -> {:ok, token}
    end
  end

  defp transaction_scalar_projection(_value, _issues), do: :drop

  defp transaction_maybe_drop_semantic_projection({:ok, _projection, nodes, issues, stats}, [
         _issue | _rest
       ]),
       do: {:ok, :drop, nodes, issues, stats}

  defp transaction_maybe_drop_semantic_projection(result, _semantic_issues), do: result

  defp transaction_path_semantic_issues(value, path, scope, segments) do
    cond do
      TransactionScan.accepted_state_evidence_container_segments?(segments) ->
        transaction_state_evidence_container_issues(value, path, scope, segments)

      TransactionScan.state_evidence_container_segments?(segments) ->
        transaction_state_evidence_container_issues(value, path, scope, segments)

      TransactionScan.state_epoch_seconds_segments?(segments) ->
        transaction_state_epoch_seconds_issues(value, path, scope, segments)

      TransactionScan.covariance_matrix_row_segments?(segments) ->
        transaction_covariance_matrix_row_issues(value, path, scope, segments)

      TransactionScan.covariance_matrix_segments?(segments) ->
        transaction_covariance_matrix_issues(value, path, scope, segments)

      TransactionScan.covariance_component_order_segments?(segments) ->
        transaction_component_order_issues(value, path, scope, segments)

      TransactionScan.covariance_status_segments?(segments) ->
        transaction_covariance_status_issues(value, path, scope, segments)

      TransactionScan.covariance_reference_frame_segments?(segments) ->
        transaction_covariance_reference_frame_issues(value, path, scope, segments)

      TransactionScan.covariance_propagation_status_segments?(segments) ->
        transaction_covariance_propagation_status_issues(value, path, scope, segments)

      TransactionScan.direct_covariance_epoch_segments?(segments) ->
        transaction_direct_covariance_epoch_issues(value, path, scope, segments)

      TransactionScan.covariance_unit_contract_segments?(segments) ->
        transaction_container_shape_issues(
          value,
          path,
          scope,
          segments,
          "invalid_covariance_unit_contract_shape"
        )

      TransactionScan.covariance_frame_binding_segments?(segments) ->
        transaction_container_shape_issues(
          value,
          path,
          scope,
          segments,
          "invalid_covariance_frame_binding_shape"
        )

      TransactionScan.covariance_epoch_binding_segments?(segments) ->
        transaction_container_shape_issues(
          value,
          path,
          scope,
          segments,
          "invalid_covariance_epoch_binding_shape"
        )

      TransactionScan.covariance_numerical_check_segments?(segments) ->
        transaction_container_shape_issues(
          value,
          path,
          scope,
          segments,
          "invalid_covariance_numerical_check_shape"
        )

      TransactionScan.covariance_epoch_binding_text_segments?(segments) ->
        transaction_covariance_epoch_binding_text_issues(value, path, scope, segments)

      TransactionScan.covariance_epoch_binding_seconds_segments?(segments) ->
        transaction_covariance_epoch_binding_seconds_issues(value, path, scope, segments)

      TransactionScan.identity_container_segments?(segments) ->
        transaction_source_identity_issues(value, path, scope, segments)

      TransactionScan.identity_authority_claim_segments?(segments) ->
        transaction_identity_authority_claim_issues(value, path, segments)

      TransactionScan.authority_claim_segments?(segments) ->
        transaction_authority_claim_issues(value, path)

      true ->
        []
    end
  end

  defp transaction_state_evidence_container_issues(nil, _path, _scope, _segments), do: []

  defp transaction_state_evidence_container_issues(%{}, _path, _scope, _segments), do: []

  defp transaction_state_evidence_container_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_accepted_state_evidence_container_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_state_epoch_seconds_issues(value, path, scope, segments)
       when is_integer(value) do
    if Bounds.integer?(value) do
      []
    else
      [
        Issue.new(
          "invalid_state_epoch_seconds_shape",
          path,
          "oversize_integer",
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_state_epoch_seconds_issues(value, path, scope, segments)
       when is_float(value) do
    if Bounds.number?(value) do
      []
    else
      [
        Issue.new(
          "invalid_state_epoch_seconds_shape",
          path,
          "invalid_float",
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_state_epoch_seconds_issues(nil, path, scope, segments),
    do: [
      Issue.new(
        "invalid_state_epoch_seconds_shape",
        path,
        "nil",
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_state_epoch_seconds_issues("", path, scope, segments),
    do: [
      Issue.new(
        "invalid_state_epoch_seconds_shape",
        path,
        "empty",
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_state_epoch_seconds_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_state_epoch_seconds_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_covariance_matrix_row_issues(value, _path, _scope, _segments)
       when is_list(value),
       do: []

  defp transaction_covariance_matrix_row_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_covariance_matrix_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_covariance_matrix_issues(value, _path, _scope, _segments)
       when is_list(value),
       do: []

  defp transaction_covariance_matrix_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_covariance_matrix_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_component_order_issues(value, _path, _scope, _segments)
       when value in [nil, ""],
       do: []

  defp transaction_component_order_issues(value, _path, _scope, _segments)
       when is_list(value),
       do: []

  defp transaction_component_order_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "unsupported_covariance_component_order",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_covariance_status_issues(value, _path, _scope, _segments)
       when value in [nil, ""] do
    []
  end

  defp transaction_covariance_status_issues(value, path, scope, segments) do
    if CovarianceRules.covariance_status_supported?(value) do
      []
    else
      [
        Issue.new(
          "unsupported_covariance_status",
          path,
          EvidenceValues.encoded_value(value),
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_covariance_reference_frame_issues(value, _path, _scope, _segments)
       when value in [nil, ""],
       do: []

  defp transaction_covariance_reference_frame_issues(value, path, scope, segments) do
    if CovarianceRules.reference_frame_supported?(value) do
      []
    else
      [
        Issue.new(
          "unsupported_covariance_reference_frame",
          path,
          EvidenceValues.encoded_value(value),
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_covariance_propagation_status_issues(value, _path, _scope, _segments)
       when value in [nil, ""],
       do: []

  defp transaction_covariance_propagation_status_issues(value, path, scope, segments) do
    if CovarianceRules.propagation_status_supported?(value) do
      []
    else
      [
        Issue.new(
          "covariance_propagation_or_filtering_claimed",
          path,
          EvidenceValues.encoded_value(value),
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_direct_covariance_epoch_issues(value, path, scope, segments) do
    case EvidenceValues.nonempty_binary_text(value) do
      nil ->
        [
          Issue.new(
            "invalid_covariance_epoch_shape",
            path,
            EvidenceValues.invalid_text_detail(value),
            Support.delete_action(scope, segments)
          )
        ]

      _text ->
        []
    end
  end

  defp transaction_container_shape_issues(%{}, _path, _scope, _segments, _reason), do: []

  defp transaction_container_shape_issues(nil, _path, _scope, _segments, _reason), do: []

  defp transaction_container_shape_issues(value, path, scope, segments, reason),
    do: [
      Issue.new(
        reason,
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_covariance_epoch_binding_text_issues(value, path, scope, segments) do
    case EvidenceValues.nonempty_binary_text(value) do
      nil ->
        [
          Issue.new(
            "invalid_covariance_epoch_binding_shape",
            path,
            EvidenceValues.invalid_text_detail(value),
            Support.delete_action(scope, segments)
          )
        ]

      _text ->
        []
    end
  end

  defp transaction_covariance_epoch_binding_seconds_issues(value, path, scope, segments)
       when is_number(value) do
    if Bounds.number?(value) do
      []
    else
      [
        Issue.new(
          "invalid_covariance_epoch_binding_shape",
          path,
          EvidenceValues.encoded_value(value),
          Support.delete_action(scope, segments)
        )
      ]
    end
  end

  defp transaction_covariance_epoch_binding_seconds_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_covariance_epoch_binding_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_source_identity_issues(%{}, _path, _scope, _segments), do: []

  defp transaction_source_identity_issues(value, path, scope, segments),
    do: [
      Issue.new(
        "invalid_source_identity_shape",
        path,
        EvidenceValues.encoded_value(value),
        Support.delete_action(scope, segments)
      )
    ]

  defp transaction_identity_authority_claim_issues(value, path, segments) do
    if Preflight.affirmative_authority_claim?(value) do
      reason =
        case List.last(segments) do
          "authority" -> "claimed_content_identity_authority"
          _field -> "authenticated_source_identity_claim"
        end

      [Issue.new(reason, path, EvidenceValues.encoded_value(value))]
    else
      []
    end
  end

  defp transaction_authority_claim_issues(value, path) do
    if Preflight.affirmative_authority_claim?(value) do
      [Issue.new("claimed_content_identity_authority", path, EvidenceValues.encoded_value(value))]
    else
      []
    end
  end
end
