defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.CovarianceSignatures do
  @moduledoc """
  Covariance signature comparison and quality predicates for the refresh-wrapper transaction.
  """

  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.CovarianceRules
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.TransactionRecords

  @allowed_covariance_statuses EvidenceSpec.allowed_covariance_statuses()
  @component_order EvidenceSpec.component_order()
  @covariance_numerical_check_claim EvidenceSpec.covariance_numerical_check_claim()
  @covariance_numerical_check_name EvidenceSpec.covariance_numerical_check_name()
  @supported_ref_frames EvidenceSpec.supported_ref_frames()
  @supported_time_scales EvidenceSpec.supported_time_scales()
  @supported_unit_declarations EvidenceSpec.supported_unit_declarations()

  @doc false
  def transaction_quality_complete?(quality) do
    transaction_complete_covariance_status?(
      TransactionRecords.transaction_field_record(quality, "covariance_status")
    ) and
      transaction_component_order_supported?(Map.get(quality, :component_order)) and
      transaction_matrix_shape(Map.get(quality, :matrix)) == :ok and
      transaction_unit_contract_supported?(Map.get(quality, :unit_contract)) and
      transaction_frame_binding_supported?(Map.get(quality, :frame_binding)) and
      transaction_epoch_binding_supported?(Map.get(quality, :epoch_binding)) and
      transaction_numerical_check_supported?(Map.get(quality, :numerical_check)) and
      transaction_propagation_supported?(
        TransactionRecords.transaction_field_record(quality, "covariance_propagation_status")
      )
  end

  defp transaction_complete_covariance_status?(%{present?: true, normalized: status}),
    do: status in @allowed_covariance_statuses and status != "not_present"

  defp transaction_complete_covariance_status?(_record), do: false

  defp transaction_propagation_supported?(%{
         present?: true,
         normalized: "metadata_only_not_propagated"
       }),
       do: true

  defp transaction_propagation_supported?(_record), do: false

  defp transaction_unit_contract_supported?(%{present?: true} = contract),
    do: match?({:ok, _signature}, transaction_unit_contract_signature(contract))

  defp transaction_unit_contract_supported?(_contract), do: false

  defp transaction_frame_binding_supported?(%{present?: true} = binding),
    do: match?({:ok, _signature}, transaction_frame_binding_signature(binding))

  defp transaction_frame_binding_supported?(_binding), do: false

  defp transaction_epoch_binding_supported?(%{present?: true} = binding),
    do: match?({:ok, _signature}, transaction_epoch_binding_signature(binding))

  defp transaction_epoch_binding_supported?(_binding), do: false

  defp transaction_numerical_check_supported?(%{present?: true} = check) do
    Map.get(TransactionRecords.transaction_member_record(check, "status") || %{}, :normalized) ==
      "passed" and
      transaction_member_exact_text?(check, "name", @covariance_numerical_check_name) and
      transaction_member_exact_text?(check, "claim", @covariance_numerical_check_claim)
  end

  defp transaction_numerical_check_supported?(_check), do: false

  @doc false
  def transaction_required_member_issues(record, key, allowed, path, reason) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      nil ->
        [Issue.new(reason, field_path)]

      %{text: text, detail: detail} ->
        cond do
          is_binary(text) and text in allowed -> []
          is_binary(text) -> [Issue.new(reason, field_path, detail)]
          true -> [Issue.new(reason, field_path, detail)]
        end
    end
  end

  @doc false
  def transaction_required_exact_text_issues(record, key, expected, path) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      nil ->
        [Issue.new("invalid_covariance_unit_contract_shape", field_path)]

      %{text: ^expected} ->
        []

      %{text: nil, detail: detail} ->
        [Issue.new("invalid_covariance_unit_contract_shape", field_path, detail)]

      %{detail: detail} ->
        [Issue.new("unsupported_covariance_unit_contract", field_path, detail)]
    end
  end

  @doc false
  def transaction_required_binary_text_issues(record, key, path, reason) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      nil -> [Issue.new(reason, field_path)]
      %{binary_text: text} when is_binary(text) -> []
      %{invalid_text_detail: detail} -> [Issue.new(reason, field_path, detail)]
      %{detail: detail} -> [Issue.new(reason, field_path, detail)]
    end
  end

  @doc false
  def transaction_required_false_issues(record, key, path, invalid_reason, true_reason) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      %{boolean: false} -> []
      %{boolean: true} -> [Issue.new(true_reason, field_path)]
      %{detail: detail} -> [Issue.new(invalid_reason, field_path, detail)]
      nil -> [Issue.new(invalid_reason, field_path)]
    end
  end

  @doc false
  def transaction_required_true_issues(record, key, path, false_reason) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      %{boolean: true} ->
        []

      %{boolean: false} ->
        [Issue.new(false_reason, field_path)]

      %{detail: detail} ->
        [Issue.new("invalid_covariance_epoch_binding_shape", field_path, detail)]

      nil ->
        [Issue.new("invalid_covariance_epoch_binding_shape", field_path)]
    end
  end

  @doc false
  def transaction_optional_true_issues(record, key, path, false_reason) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      nil ->
        []

      %{boolean: true} ->
        []

      %{boolean: false} ->
        [Issue.new(false_reason, field_path)]

      %{detail: detail} ->
        [Issue.new("invalid_covariance_frame_binding_shape", field_path, detail)]
    end
  end

  @doc false
  def transaction_unit_component_order_issues(contract, path) do
    case Map.get(contract, :component_order) do
      %{present?: true} = order ->
        if transaction_component_order_supported?(order) do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_component_order",
              path <> ".component_order",
              transaction_order_detail(order)
            )
          ]
        end

      _order ->
        [
          Issue.new(
            "unsupported_covariance_component_order",
            path <> ".component_order",
            "missing"
          )
        ]
    end
  end

  @doc false
  def transaction_epoch_seconds_consistency_issues(binding, state_epoch_s, path, field) do
    field_path = path <> "." <> field

    case TransactionRecords.transaction_member_record(binding, field) do
      nil ->
        []

      %{number: value} when is_number(value) ->
        transaction_state_epoch_seconds_consistency_issues(value, state_epoch_s, field_path)

      %{detail: detail} ->
        [Issue.new("invalid_covariance_epoch_binding_shape", field_path, detail)]
    end
  end

  defp transaction_state_epoch_seconds_consistency_issues(
         value,
         %{status: :present, value: state_value},
         path
       ) do
    if state_value == value do
      []
    else
      [Issue.new("covariance_epoch_mismatch", path)]
    end
  end

  defp transaction_state_epoch_seconds_consistency_issues(_value, %{status: :invalid}, path),
    do: [Issue.new("covariance_epoch_mismatch", path, "state_epoch_seconds_invalid")]

  defp transaction_state_epoch_seconds_consistency_issues(_value, _state_epoch_s, path),
    do: [Issue.new("covariance_epoch_mismatch", path, "state_epoch_seconds_missing")]

  @doc false
  def transaction_required_supported_text_issues(record, key, expected, path) do
    field_path = path <> "." <> key

    case TransactionRecords.transaction_member_record(record, key) do
      nil ->
        [Issue.new("unsupported_covariance_numerical_check", field_path, "missing")]

      %{text: ^expected} ->
        []

      %{detail: detail} ->
        [Issue.new("unsupported_covariance_numerical_check", field_path, detail)]
    end
  end

  @doc false
  def transaction_direct_reference_binding_issues(container, covariance_frame, path) do
    reference_frame = transaction_field_text(container, "covariance_reference_frame")

    if is_binary(reference_frame) and is_binary(covariance_frame) and
         reference_frame != covariance_frame do
      [Issue.new("covariance_frame_mismatch", path <> ".covariance_reference_frame")]
    else
      []
    end
  end

  @doc false
  def transaction_maybe_mismatch_issue(true, reason, path), do: [Issue.new(reason, path)]
  def transaction_maybe_mismatch_issue(false, _reason, _path), do: []

  @doc false
  def transaction_component_order_supported?(%{present?: true, count: 6, items: items}) do
    Enum.all?(0..5, fn index -> Map.get(items, index) == Enum.at(@component_order, index) end)
  end

  def transaction_component_order_supported?(_order), do: false

  @doc false
  def transaction_order_detail(%{shape: :improper}), do: "expected_proper_component_order"
  def transaction_order_detail(%{shape: :oversize}), do: "expected_six_component_order"
  def transaction_order_detail(_order), do: "unsupported_component_order"

  @doc false
  def transaction_matrix_shape(%{present?: true, shape: :improper}),
    do: {:error, "expected_proper_6x6_numeric_matrix"}

  def transaction_matrix_shape(%{present?: true, shape: :oversize}),
    do: {:error, "expected_6x6_numeric_matrix"}

  def transaction_matrix_shape(%{present?: true, outer_count: 6, rows: rows}) do
    if Enum.all?(0..5, fn row_index ->
         transaction_matrix_row_supported?(Map.get(rows, row_index))
       end) do
      :ok
    else
      {:error, "expected_six_numeric_rows_with_six_numeric_values_each"}
    end
  end

  def transaction_matrix_shape(%{present?: true}), do: {:error, "expected_6x6_numeric_matrix"}
  def transaction_matrix_shape(_matrix), do: {:error, "expected_6x6_numeric_matrix"}

  defp transaction_matrix_row_supported?(%{shape: :ok, count: 6, values: values}) do
    Enum.all?(0..5, fn column_index -> Map.get(values, column_index) == :number end)
  end

  defp transaction_matrix_row_supported?(_row), do: false

  defp transaction_unit_contract_signature(contract) do
    with {:ok, declaration} <-
           transaction_signature_text_member(
             contract,
             "declaration",
             @supported_unit_declarations
           ),
         {:ok, position_position} <- transaction_signature_text(contract, "position_position"),
         {:ok, position_velocity} <- transaction_signature_text(contract, "position_velocity"),
         {:ok, velocity_velocity} <- transaction_signature_text(contract, "velocity_velocity"),
         {:ok, false} <- transaction_signature_false(contract, "mixed_unit_declarations"),
         true <- transaction_component_order_supported?(Map.get(contract, :component_order)),
         true <- position_position == "km**2",
         true <- position_velocity == "km**2/s",
         true <- velocity_velocity == "km**2/s**2" do
      {:ok, {:unit_contract, declaration, @component_order}}
    else
      _error -> :error
    end
  end

  defp transaction_frame_binding_signature(binding) do
    with {:ok, source_frame} <-
           transaction_signature_text_member(binding, "source_ref_frame", @supported_ref_frames),
         {:ok, covariance_frame} <-
           transaction_signature_text_member(
             binding,
             "covariance_ref_frame",
             @supported_ref_frames
           ),
         {:ok, accepted_state_frame} <-
           transaction_signature_text_member(binding, "accepted_state_frame", [
             "earth_inertial_j2000"
           ]),
         {:ok, false} <- transaction_signature_false(binding, "conversion_applied"),
         :ok <- transaction_signature_optional_true(binding, "matched"),
         true <- source_frame == covariance_frame do
      {:ok, {:frame_binding, source_frame, covariance_frame, accepted_state_frame}}
    else
      _error -> :error
    end
  end

  defp transaction_epoch_binding_signature(binding) do
    with {:ok, state_epoch} <- transaction_signature_binary_text(binding, "state_epoch"),
         {:ok, covariance_epoch} <- transaction_signature_binary_text(binding, "covariance_epoch"),
         {:ok, time_scale} <-
           transaction_signature_text_member(binding, "time_scale", @supported_time_scales),
         {:ok, true} <- transaction_signature_true(binding, "matched"),
         :ok <- transaction_signature_optional_number(binding, "seconds"),
         :ok <- transaction_signature_optional_number(binding, "femtoseconds"),
         true <- state_epoch == covariance_epoch do
      {:ok, {:epoch_binding, state_epoch, covariance_epoch, time_scale}}
    else
      _error -> :error
    end
  end

  defp transaction_signature_text_member(record, key, allowed) do
    case transaction_signature_text(record, key) do
      {:ok, value} -> if value in allowed, do: {:ok, value}, else: :error
      _result -> :error
    end
  end

  defp transaction_signature_text(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{text: text} when is_binary(text) -> {:ok, text}
      _record -> :error
    end
  end

  defp transaction_signature_binary_text(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{binary_text: text} when is_binary(text) -> {:ok, text}
      _record -> :error
    end
  end

  defp transaction_signature_false(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{boolean: false} -> {:ok, false}
      _record -> :error
    end
  end

  defp transaction_signature_true(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{boolean: true} -> {:ok, true}
      _record -> :error
    end
  end

  defp transaction_signature_optional_true(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{boolean: true} -> :ok
      nil -> :ok
      _record -> :error
    end
  end

  defp transaction_signature_optional_number(record, key) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{number: value} when is_number(value) -> :ok
      nil -> :ok
      _record -> :error
    end
  end

  defp transaction_member_exact_text?(record, key, expected) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{text: ^expected} -> true
      _record -> false
    end
  end

  @doc false
  def transaction_required_text_member(record, key, allowed) do
    case TransactionRecords.transaction_member_record(record, key) do
      %{text: text} when is_binary(text) -> if text in allowed, do: text, else: nil
      _record -> nil
    end
  end

  defp transaction_field_text(container, key) do
    case TransactionRecords.transaction_field_record(container, key) do
      %{text: text} when is_binary(text) -> text
      _record -> nil
    end
  end

  @doc false
  def transaction_direct_epoch_text(container) do
    case TransactionRecords.transaction_field_record(container, "covariance_epoch") do
      %{binary_text: text} when is_binary(text) -> text
      _record -> nil
    end
  end

  @doc false
  def transaction_epoch_binding_text(binding, key) do
    case TransactionRecords.transaction_member_record(binding, key) do
      %{binary_text: text} when is_binary(text) -> text
      _record -> nil
    end
  end

  @doc false
  def transaction_status_detail(nil), do: "unsupported_or_missing"

  def transaction_status_detail(%{normalized: nil}), do: "unsupported_or_missing"

  def transaction_status_detail(%{normalized: status}) when is_binary(status), do: status

  def transaction_status_detail(%{detail: detail}), do: detail

  @doc false
  def transaction_covariance_signature_conflict_issues(containers, path, field) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {{name, container}, index} ->
      case transaction_covariance_signature(container, field) do
        {:ok, signature} -> [{index, name, signature}]
        :error -> []
      end
    end)
    |> transaction_signature_conflict_issues(path, field)
  end

  defp transaction_signature_conflict_issues([], _path, _field), do: []

  defp transaction_signature_conflict_issues(
         [{source_index, _source_name, source_signature} | signatures],
         path,
         field
       ) do
    Enum.flat_map(signatures, fn {_index, name, signature} ->
      if signature == source_signature do
        []
      else
        [
          Issue.new(
            CovarianceRules.covariance_signature_conflict_reason(field),
            path <> "." <> name <> "." <> field,
            "conflicts_with_" <> CovarianceRules.covariance_container_name(source_index)
          )
        ]
      end
    end)
  end

  defp transaction_covariance_signature(container, "covariance_reference_frame") do
    case TransactionRecords.transaction_field_record(container, "covariance_reference_frame") do
      %{text: text} when is_binary(text) ->
        if text in @supported_ref_frames do
          {:ok, {:reference_frame, text}}
        else
          :error
        end

      _record ->
        :error
    end
  end

  defp transaction_covariance_signature(container, "covariance_epoch") do
    case TransactionRecords.transaction_field_record(container, "covariance_epoch") do
      %{binary_text: text} when is_binary(text) -> {:ok, {:epoch, text}}
      _record -> :error
    end
  end

  defp transaction_covariance_signature(container, "covariance_unit_contract") do
    transaction_unit_contract_signature(Map.get(container, :unit_contract, %{}))
  end

  defp transaction_covariance_signature(container, "covariance_frame_binding") do
    transaction_frame_binding_signature(Map.get(container, :frame_binding, %{}))
  end

  defp transaction_covariance_signature(container, "covariance_epoch_binding") do
    transaction_epoch_binding_signature(Map.get(container, :epoch_binding, %{}))
  end

  defp transaction_covariance_signature(_container, _field), do: :error
end
