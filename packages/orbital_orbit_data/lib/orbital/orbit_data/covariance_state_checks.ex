defmodule Orbital.OrbitData.CovarianceStateChecks do
  @moduledoc """
  Per-state covariance acceptance checks for accepted planning state spacecraft states.
  """

  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.CovarianceRules
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues

  @covariance_numerical_check_claim EvidenceSpec.covariance_numerical_check_claim()
  @covariance_numerical_check_name EvidenceSpec.covariance_numerical_check_name()
  @supported_unit_declarations EvidenceSpec.supported_unit_declarations()

  @doc false
  def state_container_shape_issues(state, path) do
    Enum.flat_map(~w(quality metadata provenance source), fn key ->
      case EvidenceValues.fetch_public_field(state, key) do
        {:ok, nil} ->
          []

        {:ok, value} when is_map(value) ->
          []

        {:ok, _value} ->
          [Issue.new("invalid_accepted_state_evidence_container_shape", path <> "." <> key)]

        _result ->
          []
      end
    end)
  end

  @doc false
  def state_covariance_partial_issues(_state, _path, false), do: []

  def state_covariance_partial_issues(state, path, true) do
    quality = EvidenceValues.map_field(state, "quality")

    if CovarianceRules.complete_quality_covariance?(quality) do
      []
    else
      [Issue.new("partial_covariance_evidence", path <> ".quality")]
    end
  end

  @doc false
  def state_covariance_reference_frame_issues(containers, path) do
    frame_issues =
      containers
      |> Enum.with_index()
      |> Enum.flat_map(fn {container, index} ->
        container_path = covariance_container_path(path, index)

        CovarianceRules.field_issues(
          container,
          "covariance_reference_frame",
          container_path <> ".covariance_reference_frame",
          "unsupported_covariance_reference_frame",
          &CovarianceRules.reference_frame_supported?/1
        ) ++ direct_reference_binding_issues(container, container_path)
      end)

    frame_issues ++
      CovarianceRules.covariance_signature_conflict_issues(
        containers,
        path,
        "covariance_reference_frame"
      )
  end

  @doc false
  def state_covariance_status_issues(containers, path) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      case EvidenceValues.fetch_public_field(container, "covariance_status") do
        {:ok, status} when status in [nil, ""] ->
          []

        {:ok, status} ->
          if CovarianceRules.covariance_status_supported?(status) do
            []
          else
            [
              Issue.new(
                "unsupported_covariance_status",
                covariance_container_path(path, index) <> ".covariance_status",
                EvidenceValues.encoded_value(status)
              )
            ]
          end

        _result ->
          []
      end
    end)
  end

  @doc false
  def state_covariance_component_order_issues(containers, path) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      CovarianceRules.field_issues(
        container,
        "covariance_component_order",
        covariance_container_path(path, index) <> ".covariance_component_order",
        "unsupported_covariance_component_order",
        &CovarianceRules.component_order_supported?/1
      )
    end)
  end

  @doc false
  def state_covariance_matrix_issues(containers, path) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      case EvidenceValues.fetch_public_field(container, "covariance_matrix_6x6") do
        {:ok, matrix} ->
          case CovarianceRules.covariance_matrix_shape(matrix) do
            :ok ->
              []

            {:error, detail} ->
              [
                Issue.new(
                  "invalid_covariance_matrix_shape",
                  covariance_container_path(path, index) <> ".covariance_matrix_6x6",
                  detail
                )
              ]
          end

        _result ->
          []
      end
    end)
  end

  @doc false
  def state_covariance_unit_issues(containers, path) do
    unit_issues =
      containers
      |> Enum.with_index()
      |> Enum.flat_map(fn {container, index} ->
        unit_contract_field_issues(container, covariance_container_path(path, index))
      end)

    unit_issues ++
      CovarianceRules.covariance_signature_conflict_issues(
        containers,
        path,
        "covariance_unit_contract"
      )
  end

  defp direct_reference_binding_issues(container, container_path) do
    reference_frame =
      EvidenceValues.exact_bounded_text(
        EvidenceValues.field(container, "covariance_reference_frame")
      )

    field_path = container_path <> ".covariance_reference_frame"

    case EvidenceValues.fetch_public_field(container, "covariance_frame_binding") do
      {:ok, %{} = binding} ->
        binding_frame =
          EvidenceValues.exact_bounded_text(EvidenceValues.field(binding, "covariance_ref_frame"))

        if is_binary(reference_frame) and is_binary(binding_frame) and
             reference_frame != binding_frame do
          [Issue.new("covariance_frame_mismatch", field_path)]
        else
          []
        end

      _result ->
        []
    end
  end

  defp unit_contract_field_issues(container, container_path) do
    field_path = container_path <> ".covariance_unit_contract"

    case EvidenceValues.fetch_public_field(container, "covariance_unit_contract") do
      {:ok, nil} ->
        []

      {:ok, %{} = contract} ->
        unit_contract_issues(contract, field_path)

      {:ok, _contract} ->
        [Issue.new("invalid_covariance_unit_contract_shape", field_path)]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  defp unit_contract_issues(contract, path) do
    []
    |> Kernel.++(
      CovarianceRules.required_text_member_issues(
        contract,
        "declaration",
        @supported_unit_declarations,
        path,
        "unsupported_covariance_unit_contract"
      )
    )
    |> Kernel.++(
      CovarianceRules.required_text_value_issues(contract, "position_position", "km**2", path)
    )
    |> Kernel.++(
      CovarianceRules.required_text_value_issues(contract, "position_velocity", "km**2/s", path)
    )
    |> Kernel.++(
      CovarianceRules.required_text_value_issues(
        contract,
        "velocity_velocity",
        "km**2/s**2",
        path
      )
    )
    |> Kernel.++(
      CovarianceRules.required_false_value_issues(contract, "mixed_unit_declarations", path)
    )
    |> Kernel.++(CovarianceRules.required_component_order_issues(contract, path))
  end

  @doc false
  def frame_binding_field_issues(state, container, container_path) do
    field_path = container_path <> ".covariance_frame_binding"

    case EvidenceValues.fetch_public_field(container, "covariance_frame_binding") do
      {:ok, nil} ->
        []

      {:ok, %{} = binding} ->
        frame_binding_issues(state, binding, field_path)

      {:ok, _binding} ->
        [Issue.new("invalid_covariance_frame_binding_shape", field_path)]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  defp frame_binding_issues(state, binding, path) do
    {source_frame, source_frame_issues} =
      CovarianceRules.required_frame_token(binding, "source_ref_frame", path)

    {covariance_frame, covariance_frame_issues} =
      CovarianceRules.required_frame_token(binding, "covariance_ref_frame", path)

    {accepted_state_frame, accepted_state_frame_issues} =
      CovarianceRules.required_accepted_state_frame_token(binding, "accepted_state_frame", path)

    state_frame = EvidenceValues.exact_bounded_text(EvidenceValues.field(state, "frame"))

    []
    |> Kernel.++(source_frame_issues)
    |> Kernel.++(covariance_frame_issues)
    |> Kernel.++(accepted_state_frame_issues)
    |> Kernel.++(CovarianceRules.required_false_value_issues(binding, "conversion_applied", path))
    |> Kernel.++(
      CovarianceRules.optional_true_value_issues(
        binding,
        "matched",
        path,
        "covariance_frame_mismatch"
      )
    )
    |> Issue.maybe(
      is_binary(state_frame) and is_binary(accepted_state_frame) and
        state_frame != accepted_state_frame,
      "covariance_frame_mismatch",
      path <> ".accepted_state_frame"
    )
    |> Issue.maybe(
      is_binary(source_frame) and is_binary(covariance_frame) and source_frame != covariance_frame,
      "covariance_frame_mismatch",
      path <> ".covariance_ref_frame"
    )
  end

  @doc false
  def epoch_field_issues(_state, container, container_path) do
    field_path = container_path <> ".covariance_epoch"

    case EvidenceValues.fetch_public_field(container, "covariance_epoch") do
      {:ok, covariance_epoch} ->
        case EvidenceValues.nonempty_binary_text(covariance_epoch) do
          nil ->
            [
              Issue.new(
                "invalid_covariance_epoch_shape",
                field_path,
                EvidenceValues.invalid_text_detail(covariance_epoch)
              )
            ]

          epoch ->
            direct_epoch_binding_issues(container, container_path, field_path, epoch)
        end

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  defp direct_epoch_binding_issues(container, container_path, field_path, direct_epoch) do
    binding_path = container_path <> ".covariance_epoch_binding"
    binding_epoch_path = binding_path <> ".covariance_epoch"

    case EvidenceValues.fetch_public_field(container, "covariance_epoch_binding") do
      {:ok, %{} = binding} ->
        case EvidenceValues.fetch_public_field(binding, "covariance_epoch") do
          {:ok, binding_epoch} ->
            case EvidenceValues.nonempty_binary_text(binding_epoch) do
              ^direct_epoch ->
                []

              nil ->
                [
                  Issue.new(
                    "invalid_covariance_epoch_binding_shape",
                    binding_epoch_path,
                    EvidenceValues.invalid_text_detail(binding_epoch)
                  )
                ]

              _epoch ->
                [Issue.new("covariance_epoch_mismatch", field_path)]
            end

          {:alias_collision, _key} ->
            [Issue.new("atom_string_alias_collision", binding_epoch_path)]

          _result ->
            [
              Issue.new(
                "covariance_epoch_mismatch",
                field_path,
                "missing_covariance_epoch_binding"
              )
            ]
        end

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", binding_path)]

      _result ->
        [Issue.new("covariance_epoch_mismatch", field_path, "missing_covariance_epoch_binding")]
    end
  end

  @doc false
  def state_covariance_numerical_issues(containers, path) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      case EvidenceValues.fetch_public_field(container, "covariance_numerical_check") do
        {:ok, %{} = check} ->
          numerical_check_issues(
            check,
            covariance_container_path(path, index) <> ".covariance_numerical_check"
          )

        {:ok, _check} ->
          [
            Issue.new(
              "invalid_covariance_numerical_check_shape",
              covariance_container_path(path, index) <> ".covariance_numerical_check"
            )
          ]

        _result ->
          []
      end
    end)
  end

  defp numerical_check_issues(check, path) do
    status = EvidenceValues.normalized_value(EvidenceValues.field(check, "status"))

    status_issues =
      if status == "passed" do
        []
      else
        detail =
          case status do
            nil -> "unsupported_or_missing"
            value -> value
          end

        [Issue.new("unsupported_covariance_numerical_status", path <> ".status", detail)]
      end

    status_issues ++
      required_supported_text_issues(check, "name", @covariance_numerical_check_name, path) ++
      required_supported_text_issues(check, "claim", @covariance_numerical_check_claim, path)
  end

  defp required_supported_text_issues(map, key, expected, path) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, nil} ->
        [Issue.new("unsupported_covariance_numerical_check", field_path, "missing")]

      {:ok, value} ->
        if EvidenceValues.exact_bounded_text(value) == expected do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_numerical_check",
              field_path,
              EvidenceValues.encoded_value(value)
            )
          ]
        end

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        [Issue.new("unsupported_covariance_numerical_check", field_path, "missing")]
    end
  end

  @doc false
  def state_covariance_propagation_issues(containers, path) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      case EvidenceValues.fetch_public_field(container, "covariance_propagation_status") do
        {:ok, status} when status in [nil, ""] ->
          []

        {:ok, status} ->
          if CovarianceRules.propagation_status_supported?(status) do
            []
          else
            [
              Issue.new(
                "covariance_propagation_or_filtering_claimed",
                covariance_container_path(path, index) <> ".covariance_propagation_status",
                EvidenceValues.encoded_value(status)
              )
            ]
          end

        _result ->
          []
      end
    end)
  end

  @doc false
  def top_level_covariance_issues(accepted_state, states_have_evidence?, path) do
    containers = [
      EvidenceValues.map_field(accepted_state, "quality"),
      EvidenceValues.map_field(accepted_state, "provenance"),
      EvidenceValues.map_field(accepted_state, "source")
    ]

    has_top_level_covariance? =
      Enum.any?(containers, &CovarianceRules.covariance_evidence_present?/1)

    if has_top_level_covariance? and not states_have_evidence? do
      [Issue.new("partial_covariance_evidence", path <> ".provenance")]
    else
      []
    end
  end

  @doc false
  def covariance_container_path(path, 0), do: path <> ".quality"
  def covariance_container_path(path, 1), do: path <> ".metadata"
  def covariance_container_path(path, 2), do: path <> ".provenance"
  def covariance_container_path(path, _index), do: path <> ".evidence_container"
end
