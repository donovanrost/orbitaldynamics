defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.CovarianceIssues do
  @moduledoc """
  Per-field covariance issue accumulation for the single-pass refresh-wrapper transaction.
  """

  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.CovarianceSignatures
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionRecords
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidenceAuthority

  @allowed_covariance_statuses EvidenceSpec.allowed_covariance_statuses()
  @covariance_numerical_check_claim EvidenceSpec.covariance_numerical_check_claim()
  @covariance_numerical_check_name EvidenceSpec.covariance_numerical_check_name()
  @refresh_encoding_redaction ProjectionSpec.refresh_encoding_redaction()
  @refresh_projection_fields ProjectionSpec.refresh_projection_fields()
  @supported_ref_frames EvidenceSpec.supported_ref_frames()
  @supported_time_scales EvidenceSpec.supported_time_scales()
  @supported_unit_declarations EvidenceSpec.supported_unit_declarations()

  @doc false
  def analyze_refresh_wrapper_transaction(%{} = refresh) do
    {summary, projected, cursor} = transaction_refresh_wrapper(refresh)

    cond do
      Map.fetch!(cursor, :overflow) ->
        {summary, @refresh_encoding_redaction, :whole_refresh_redaction, cursor}

      EvidenceValues.field(summary, "accepted_state_encoding_projection_required") == true ->
        {summary, projected, :complete_projected_refresh, cursor}

      true ->
        {summary, refresh, :byte_preserve_raw_refresh, cursor}
    end
  end

  defp transaction_refresh_wrapper(%{} = refresh) do
    stats = transaction_initial_stats()

    case TransactionRecords.transaction_known_map(
           refresh,
           @refresh_projection_fields,
           "$.candidate_refresh",
           "candidate_refresh",
           [],
           0,
           0,
           stats
         ) do
      {:ok, projected, nodes, issues, stats} ->
        {transaction_summary(stats, issues), projected, %{nodes: nodes, overflow: false}}

      {:overflow, nodes, issues, stats} ->
        {transaction_summary(stats, issues), nil, %{nodes: nodes, overflow: true}}
    end
  end

  defp transaction_summary(stats, issues) do
    semantic_issues = transaction_semantic_issues(stats)
    states_with_evidence = transaction_states_with_covariance_evidence_count(stats)

    AcceptedStateEvidenceAuthority.base_summary(
      Map.fetch!(stats, :spacecraft_state_count),
      states_with_evidence
    )
    |> Map.put("state_evidence_scope", "accepted_planning_state.spacecraft_states")
    |> Preflight.put_issue_summary(issues ++ semantic_issues)
  end

  defp transaction_initial_stats do
    %{
      spacecraft_state_count: 0,
      states: %{},
      top_level_covariance: %{}
    }
  end

  defp transaction_semantic_issues(stats) do
    states_with_evidence = transaction_states_with_covariance_evidence_count(stats)

    transaction_state_accumulator_issues(Map.get(stats, :states, %{})) ++
      transaction_top_level_accumulator_issues(
        Map.get(stats, :top_level_covariance, %{}),
        states_with_evidence > 0
      )
  end

  defp transaction_states_with_covariance_evidence_count(stats) do
    stats
    |> Map.get(:states, %{})
    |> Enum.count(fn {_index, state} -> transaction_state_covariance_evidence_present?(state) end)
  end

  defp transaction_state_covariance_evidence_present?(state) do
    state
    |> Map.get(:containers, %{})
    |> Map.take(["quality", "metadata", "provenance"])
    |> Enum.any?(fn {_name, container} -> Map.get(container, :evidence_present?, false) end)
  end

  defp transaction_state_accumulator_issues(states) do
    states
    |> Enum.sort_by(fn {index, _state} -> index end)
    |> Enum.flat_map(fn {index, state} -> transaction_state_accumulator_issues(index, state) end)
  end

  defp transaction_state_accumulator_issues(index, state) do
    path = "$.accepted_planning_state.spacecraft_states[#{index}]"
    containers = transaction_state_covariance_containers(state)
    covariance_present? = transaction_state_covariance_evidence_present?(state)

    partial_issues =
      if covariance_present? and
           not CovarianceSignatures.transaction_quality_complete?(
             transaction_named_container(containers, "quality")
           ) do
        [Issue.new("partial_covariance_evidence", path <> ".quality")]
      else
        []
      end

    container_issues =
      containers
      |> Enum.flat_map(fn {name, container} ->
        transaction_covariance_container_accumulator_issues(state, container, path <> "." <> name)
      end)

    conflict_issues =
      ~w(
        covariance_reference_frame
        covariance_epoch
        covariance_unit_contract
        covariance_frame_binding
        covariance_epoch_binding
      )
      |> Enum.flat_map(fn field ->
        CovarianceSignatures.transaction_covariance_signature_conflict_issues(
          containers,
          path,
          field
        )
      end)

    partial_issues ++ container_issues ++ conflict_issues
  end

  defp transaction_state_covariance_containers(state) do
    stored_containers = Map.get(state, :containers, %{})

    ~w(quality metadata provenance)
    |> Enum.map(fn name ->
      {name,
       Map.get(
         stored_containers,
         name,
         TransactionRecords.transaction_empty_covariance_container()
       )}
    end)
  end

  defp transaction_named_container(containers, name) do
    case Enum.find(containers, fn {container_name, _container} -> container_name == name end) do
      {_name, container} -> container
      nil -> TransactionRecords.transaction_empty_covariance_container()
    end
  end

  defp transaction_top_level_accumulator_issues(top_level_containers, states_have_evidence?) do
    containers =
      ~w(quality provenance source)
      |> Enum.map(fn name ->
        {name,
         Map.get(
           top_level_containers,
           name,
           TransactionRecords.transaction_empty_covariance_container()
         )}
      end)

    top_level_has_covariance? =
      Enum.any?(containers, fn {_name, container} ->
        Map.get(container, :evidence_present?, false)
      end)

    partial_issues =
      if top_level_has_covariance? and not states_have_evidence? do
        [Issue.new("partial_covariance_evidence", "$.accepted_planning_state.provenance")]
      else
        []
      end

    container_issues =
      containers
      |> Enum.flat_map(fn {name, container} ->
        transaction_covariance_container_accumulator_issues(
          TransactionRecords.transaction_default_state(),
          container,
          "$.accepted_planning_state." <> name
        )
      end)

    conflict_issues =
      ~w(
        covariance_reference_frame
        covariance_epoch
        covariance_unit_contract
        covariance_frame_binding
        covariance_epoch_binding
      )
      |> Enum.flat_map(fn field ->
        CovarianceSignatures.transaction_covariance_signature_conflict_issues(
          containers,
          "$.accepted_planning_state",
          field
        )
      end)

    partial_issues ++ container_issues ++ conflict_issues
  end

  defp transaction_covariance_container_accumulator_issues(state, container, path) do
    transaction_reference_frame_accumulator_issues(container, path) ++
      transaction_status_accumulator_issues(container, path) ++
      transaction_component_order_accumulator_issues(container, path) ++
      transaction_matrix_accumulator_issues(container, path) ++
      transaction_unit_contract_accumulator_issues(container, path) ++
      transaction_frame_binding_accumulator_issues(state, container, path) ++
      transaction_direct_epoch_accumulator_issues(container, path) ++
      transaction_epoch_binding_accumulator_issues(state, container, path) ++
      transaction_numerical_check_accumulator_issues(container, path) ++
      transaction_propagation_accumulator_issues(container, path)
  end

  defp transaction_reference_frame_accumulator_issues(container, path) do
    case TransactionRecords.transaction_field_record(container, "covariance_reference_frame") do
      %{present?: true, empty?: true} ->
        []

      %{present?: true, text: frame, detail: detail} ->
        if frame in @supported_ref_frames do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_reference_frame",
              path <> ".covariance_reference_frame",
              detail
            )
          ]
        end

      _record ->
        []
    end
  end

  defp transaction_status_accumulator_issues(container, path) do
    case TransactionRecords.transaction_field_record(container, "covariance_status") do
      %{present?: true, empty?: true} ->
        []

      %{present?: true, normalized: status, detail: detail} ->
        if status in @allowed_covariance_statuses do
          []
        else
          [Issue.new("unsupported_covariance_status", path <> ".covariance_status", detail)]
        end

      _record ->
        []
    end
  end

  defp transaction_component_order_accumulator_issues(container, path) do
    case Map.get(container, :component_order) do
      %{present?: true} = order ->
        if CovarianceSignatures.transaction_component_order_supported?(order) do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_component_order",
              path <> ".covariance_component_order",
              CovarianceSignatures.transaction_order_detail(order)
            )
          ]
        end

      _order ->
        []
    end
  end

  defp transaction_matrix_accumulator_issues(container, path) do
    case Map.get(container, :matrix) do
      %{present?: true} = matrix ->
        case CovarianceSignatures.transaction_matrix_shape(matrix) do
          :ok ->
            []

          {:error, detail} ->
            [
              Issue.new(
                "invalid_covariance_matrix_shape",
                path <> ".covariance_matrix_6x6",
                detail
              )
            ]
        end

      _matrix ->
        []
    end
  end

  defp transaction_unit_contract_accumulator_issues(container, path) do
    contract = Map.get(container, :unit_contract, %{})

    if Map.get(contract, :present?, false) do
      contract_path = path <> ".covariance_unit_contract"

      CovarianceSignatures.transaction_required_member_issues(
        contract,
        "declaration",
        @supported_unit_declarations,
        contract_path,
        "unsupported_covariance_unit_contract"
      ) ++
        CovarianceSignatures.transaction_required_exact_text_issues(
          contract,
          "position_position",
          "km**2",
          contract_path
        ) ++
        CovarianceSignatures.transaction_required_exact_text_issues(
          contract,
          "position_velocity",
          "km**2/s",
          contract_path
        ) ++
        CovarianceSignatures.transaction_required_exact_text_issues(
          contract,
          "velocity_velocity",
          "km**2/s**2",
          contract_path
        ) ++
        CovarianceSignatures.transaction_required_false_issues(
          contract,
          "mixed_unit_declarations",
          contract_path,
          "invalid_covariance_unit_contract_shape",
          "unsupported_covariance_unit_contract"
        ) ++
        CovarianceSignatures.transaction_unit_component_order_issues(contract, contract_path)
    else
      []
    end
  end

  defp transaction_frame_binding_accumulator_issues(state, container, path) do
    binding = Map.get(container, :frame_binding, %{})

    if Map.get(binding, :present?, false) do
      binding_path = path <> ".covariance_frame_binding"
      state_frame = Map.get(state, :frame)

      source_frame =
        CovarianceSignatures.transaction_required_text_member(
          binding,
          "source_ref_frame",
          @supported_ref_frames
        )

      covariance_frame =
        CovarianceSignatures.transaction_required_text_member(
          binding,
          "covariance_ref_frame",
          @supported_ref_frames
        )

      accepted_state_frame =
        CovarianceSignatures.transaction_required_text_member(binding, "accepted_state_frame", [
          "earth_inertial_j2000"
        ])

      CovarianceSignatures.transaction_required_member_issues(
        binding,
        "source_ref_frame",
        @supported_ref_frames,
        binding_path,
        "invalid_covariance_frame_binding_shape"
      ) ++
        CovarianceSignatures.transaction_required_member_issues(
          binding,
          "covariance_ref_frame",
          @supported_ref_frames,
          binding_path,
          "invalid_covariance_frame_binding_shape"
        ) ++
        CovarianceSignatures.transaction_required_member_issues(
          binding,
          "accepted_state_frame",
          ["earth_inertial_j2000"],
          binding_path,
          "invalid_covariance_frame_binding_shape"
        ) ++
        CovarianceSignatures.transaction_required_false_issues(
          binding,
          "conversion_applied",
          binding_path,
          "invalid_covariance_frame_binding_shape",
          "covariance_frame_conversion_claimed"
        ) ++
        CovarianceSignatures.transaction_optional_true_issues(
          binding,
          "matched",
          binding_path,
          "covariance_frame_mismatch"
        ) ++
        CovarianceSignatures.transaction_maybe_mismatch_issue(
          is_binary(Map.get(state_frame || %{}, :text)) and is_binary(accepted_state_frame) and
            Map.get(state_frame, :text) != accepted_state_frame,
          "covariance_frame_mismatch",
          binding_path <> ".accepted_state_frame"
        ) ++
        CovarianceSignatures.transaction_maybe_mismatch_issue(
          is_binary(source_frame) and is_binary(covariance_frame) and
            source_frame != covariance_frame,
          "covariance_frame_mismatch",
          binding_path <> ".covariance_ref_frame"
        ) ++
        CovarianceSignatures.transaction_direct_reference_binding_issues(
          container,
          covariance_frame,
          path
        )
    else
      []
    end
  end

  defp transaction_direct_epoch_accumulator_issues(container, path) do
    direct_epoch = CovarianceSignatures.transaction_direct_epoch_text(container)
    binding = Map.get(container, :epoch_binding, %{})

    cond do
      is_nil(direct_epoch) ->
        []

      not Map.get(binding, :present?, false) ->
        [
          Issue.new(
            "covariance_epoch_mismatch",
            path <> ".covariance_epoch",
            "missing_covariance_epoch_binding"
          )
        ]

      is_nil(CovarianceSignatures.transaction_epoch_binding_text(binding, "covariance_epoch")) ->
        [
          Issue.new(
            "covariance_epoch_mismatch",
            path <> ".covariance_epoch",
            "missing_covariance_epoch_binding"
          )
        ]

      true ->
        []
    end
  end

  defp transaction_epoch_binding_accumulator_issues(state, container, path) do
    binding = Map.get(container, :epoch_binding, %{})

    if Map.get(binding, :present?, false) do
      binding_path = path <> ".covariance_epoch_binding"

      state_epoch_text =
        CovarianceSignatures.transaction_epoch_binding_text(binding, "state_epoch")

      covariance_epoch_text =
        CovarianceSignatures.transaction_epoch_binding_text(binding, "covariance_epoch")

      direct_epoch = CovarianceSignatures.transaction_direct_epoch_text(container)

      CovarianceSignatures.transaction_required_binary_text_issues(
        binding,
        "state_epoch",
        binding_path,
        "invalid_covariance_epoch_binding_shape"
      ) ++
        CovarianceSignatures.transaction_required_binary_text_issues(
          binding,
          "covariance_epoch",
          binding_path,
          "invalid_covariance_epoch_binding_shape"
        ) ++
        CovarianceSignatures.transaction_required_member_issues(
          binding,
          "time_scale",
          @supported_time_scales,
          binding_path,
          "invalid_covariance_epoch_binding_shape"
        ) ++
        CovarianceSignatures.transaction_required_true_issues(
          binding,
          "matched",
          binding_path,
          "covariance_epoch_mismatch"
        ) ++
        Enum.flat_map(["seconds", "femtoseconds"], fn field ->
          CovarianceSignatures.transaction_epoch_seconds_consistency_issues(
            binding,
            Map.get(state, {:epoch, field}, %{status: :missing}),
            binding_path,
            field
          )
        end) ++
        CovarianceSignatures.transaction_maybe_mismatch_issue(
          is_binary(state_epoch_text) and is_binary(covariance_epoch_text) and
            state_epoch_text != covariance_epoch_text,
          "covariance_epoch_mismatch",
          binding_path <> ".covariance_epoch"
        ) ++
        CovarianceSignatures.transaction_maybe_mismatch_issue(
          is_binary(covariance_epoch_text) and is_binary(direct_epoch) and
            covariance_epoch_text != direct_epoch,
          "covariance_epoch_mismatch",
          path <> ".covariance_epoch"
        )
    else
      []
    end
  end

  defp transaction_numerical_check_accumulator_issues(container, path) do
    check = Map.get(container, :numerical_check, %{})

    if Map.get(check, :present?, false) do
      check_path = path <> ".covariance_numerical_check"
      status = TransactionRecords.transaction_member_record(check, "status")

      status_issues =
        if Map.get(status || %{}, :normalized) == "passed" do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_numerical_status",
              check_path <> ".status",
              CovarianceSignatures.transaction_status_detail(status)
            )
          ]
        end

      status_issues ++
        CovarianceSignatures.transaction_required_supported_text_issues(
          check,
          "name",
          @covariance_numerical_check_name,
          check_path
        ) ++
        CovarianceSignatures.transaction_required_supported_text_issues(
          check,
          "claim",
          @covariance_numerical_check_claim,
          check_path
        )
    else
      []
    end
  end

  defp transaction_propagation_accumulator_issues(container, path) do
    case TransactionRecords.transaction_field_record(container, "covariance_propagation_status") do
      %{present?: true, empty?: true} ->
        []

      %{present?: true, normalized: "metadata_only_not_propagated"} ->
        []

      %{present?: true, detail: detail} ->
        [
          Issue.new(
            "covariance_propagation_or_filtering_claimed",
            path <> ".covariance_propagation_status",
            detail
          )
        ]

      _record ->
        []
    end
  end
end
