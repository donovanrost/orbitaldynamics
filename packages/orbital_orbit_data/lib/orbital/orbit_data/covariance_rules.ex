defmodule Orbital.OrbitData.CovarianceRules do
  @moduledoc """
  Covariance support predicates, signatures and conflict rules for accepted OrbitData evidence.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues

  @allowed_covariance_statuses EvidenceSpec.allowed_covariance_statuses()
  @complete_quality_fields EvidenceSpec.complete_quality_fields()
  @component_order EvidenceSpec.component_order()
  @covariance_fields EvidenceSpec.covariance_fields()
  @covariance_numerical_check_claim EvidenceSpec.covariance_numerical_check_claim()
  @covariance_numerical_check_name EvidenceSpec.covariance_numerical_check_name()
  @supported_ref_frames EvidenceSpec.supported_ref_frames()
  @supported_time_scales EvidenceSpec.supported_time_scales()
  @supported_unit_declarations EvidenceSpec.supported_unit_declarations()

  @doc false
  def complete_quality_covariance?(quality) when is_map(quality) do
    Enum.all?(@complete_quality_fields, &EvidenceValues.field_present?(quality, &1)) and
      complete_covariance_status_supported?(EvidenceValues.field(quality, "covariance_status")) and
      component_order_supported?(EvidenceValues.field(quality, "covariance_component_order")) and
      covariance_matrix_shape(EvidenceValues.field(quality, "covariance_matrix_6x6")) == :ok and
      unit_contract_supported?(EvidenceValues.field(quality, "covariance_unit_contract")) and
      frame_binding_supported?(EvidenceValues.field(quality, "covariance_frame_binding")) and
      epoch_binding_supported?(EvidenceValues.field(quality, "covariance_epoch_binding")) and
      numerical_check_supported?(EvidenceValues.field(quality, "covariance_numerical_check")) and
      propagation_status_supported?(
        EvidenceValues.field(quality, "covariance_propagation_status")
      )
  end

  @doc false
  def covariance_status_supported?(status),
    do: EvidenceValues.normalized_value(status) in @allowed_covariance_statuses

  @doc false
  def reference_frame_supported?(frame),
    do: EvidenceValues.exact_bounded_text(frame) in @supported_ref_frames

  defp complete_covariance_status_supported?(status) do
    normalized_status = EvidenceValues.normalized_value(status)
    normalized_status in @allowed_covariance_statuses and normalized_status != "not_present"
  end

  @doc false
  def propagation_status_supported?(status),
    do: EvidenceValues.normalized_value(status) == "metadata_only_not_propagated"

  @doc false
  def component_order_supported?(value) when is_list(value) do
    case Bounds.list_items(value, 6) do
      {:ok, items} ->
        if Bounds.length_of(items) == 6 do
          component_order_items_supported?(items, @component_order)
        else
          false
        end

      _items ->
        false
    end
  end

  def component_order_supported?(_value), do: false

  defp component_order_items_supported?([], []), do: true

  defp component_order_items_supported?([value | values], [expected | expected_values]) do
    EvidenceValues.exact_bounded_text(value) == expected and
      component_order_items_supported?(values, expected_values)
  end

  defp component_order_items_supported?(_values, _expected_values), do: false

  defp unit_contract_supported?(%{} = contract) do
    match?({:ok, _signature}, unit_contract_signature(contract))
  end

  defp unit_contract_supported?(_contract), do: false

  defp frame_binding_supported?(%{} = binding) do
    match?({:ok, _signature}, frame_binding_signature(binding))
  end

  defp frame_binding_supported?(_binding), do: false

  defp epoch_binding_supported?(%{} = binding) do
    match?({:ok, _signature}, epoch_binding_signature(binding))
  end

  defp epoch_binding_supported?(_binding), do: false

  defp numerical_check_supported?(%{} = check) do
    EvidenceValues.normalized_value(EvidenceValues.field(check, "status")) == "passed" and
      required_supported_text?(check, "name", @covariance_numerical_check_name) and
      required_supported_text?(check, "claim", @covariance_numerical_check_claim)
  end

  defp numerical_check_supported?(_check), do: false

  @doc false
  def field_issues(container, key, path, reason, supported?) do
    case EvidenceValues.fetch_public_field(container, key) do
      {:ok, nil} ->
        []

      {:ok, ""} ->
        []

      {:ok, value} ->
        if supported?.(value),
          do: [],
          else: [Issue.new(reason, path, EvidenceValues.encoded_value(value))]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", path)]

      _result ->
        []
    end
  end

  @doc false
  def required_text_member_issues(contract, key, allowed, path, reason) do
    {_value, issues} = required_text_member(contract, key, allowed, path, reason)
    issues
  end

  @doc false
  def required_text_value_issues(contract, key, expected, path) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(contract, key) do
      {:ok, value} ->
        case EvidenceValues.exact_bounded_text(value) do
          ^expected ->
            []

          nil ->
            [
              Issue.new(
                "invalid_covariance_unit_contract_shape",
                field_path,
                EvidenceValues.encoded_value(value)
              )
            ]

          _value ->
            [
              Issue.new(
                "unsupported_covariance_unit_contract",
                field_path,
                EvidenceValues.encoded_value(value)
              )
            ]
        end

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        [Issue.new("invalid_covariance_unit_contract_shape", field_path)]
    end
  end

  @doc false
  def required_component_order_issues(contract, path) do
    field_path = path <> ".component_order"

    case EvidenceValues.fetch_public_field(contract, "component_order") do
      {:ok, value} ->
        if component_order_supported?(value) do
          []
        else
          [
            Issue.new(
              "unsupported_covariance_component_order",
              field_path,
              EvidenceValues.encoded_value(value)
            )
          ]
        end

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        [Issue.new("unsupported_covariance_component_order", field_path, "missing")]
    end
  end

  @doc false
  def required_false_value_issues(map, "mixed_unit_declarations", path) do
    required_false_value_issues(
      map,
      "mixed_unit_declarations",
      path,
      "invalid_covariance_unit_contract_shape",
      "unsupported_covariance_unit_contract"
    )
  end

  def required_false_value_issues(map, "conversion_applied", path) do
    required_false_value_issues(
      map,
      "conversion_applied",
      path,
      "invalid_covariance_frame_binding_shape",
      "covariance_frame_conversion_claimed"
    )
  end

  def required_false_value_issues(map, key, path, invalid_reason, true_reason) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, false} -> []
      {:ok, true} -> [Issue.new(true_reason, field_path)]
      {:ok, value} -> [Issue.new(invalid_reason, field_path, EvidenceValues.encoded_value(value))]
      {:alias_collision, _key} -> [Issue.new("atom_string_alias_collision", field_path)]
      _result -> [Issue.new(invalid_reason, field_path)]
    end
  end

  @doc false
  def required_true_value_issues(map, key, path, false_reason) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, true} ->
        []

      {:ok, false} ->
        [Issue.new(false_reason, field_path)]

      {:ok, value} ->
        [
          Issue.new(
            "invalid_covariance_epoch_binding_shape",
            field_path,
            EvidenceValues.encoded_value(value)
          )
        ]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        [Issue.new("invalid_covariance_epoch_binding_shape", field_path)]
    end
  end

  @doc false
  def optional_true_value_issues(map, key, path, false_reason) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, nil} ->
        [Issue.new("invalid_covariance_frame_binding_shape", field_path)]

      {:ok, true} ->
        []

      {:ok, false} ->
        [Issue.new(false_reason, field_path)]

      {:ok, value} ->
        [
          Issue.new(
            "invalid_covariance_frame_binding_shape",
            field_path,
            EvidenceValues.encoded_value(value)
          )
        ]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  @doc false
  def optional_numeric_epoch_issues(binding, state_epoch_s, path, field) do
    field_path = path <> "." <> field

    case EvidenceValues.fetch_public_field(binding, field) do
      {:ok, value} when is_number(value) ->
        cond do
          not Bounds.number?(value) ->
            [
              Issue.new(
                "invalid_covariance_epoch_binding_shape",
                field_path,
                EvidenceValues.encoded_value(value)
              )
            ]

          true ->
            state_epoch_seconds_consistency_issues(value, state_epoch_s, field_path)
        end

      {:ok, value} ->
        [
          Issue.new(
            "invalid_covariance_epoch_binding_shape",
            field_path,
            EvidenceValues.encoded_value(value)
          )
        ]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  defp state_epoch_seconds_consistency_issues(value, {:present, state_value, _issues}, path) do
    if state_value == value do
      []
    else
      [Issue.new("covariance_epoch_mismatch", path)]
    end
  end

  defp state_epoch_seconds_consistency_issues(_value, {:invalid, _state_value, _issues}, path),
    do: [Issue.new("covariance_epoch_mismatch", path, "state_epoch_seconds_invalid")]

  defp state_epoch_seconds_consistency_issues(_value, {:missing, _state_value, _issues}, path),
    do: [Issue.new("covariance_epoch_mismatch", path, "state_epoch_seconds_missing")]

  @doc false
  def required_frame_token(binding, key, path) do
    required_text_member(
      binding,
      key,
      @supported_ref_frames,
      path,
      "invalid_covariance_frame_binding_shape"
    )
  end

  @doc false
  def required_accepted_state_frame_token(binding, key, path) do
    required_text_member(
      binding,
      key,
      ["earth_inertial_j2000"],
      path,
      "invalid_covariance_frame_binding_shape"
    )
  end

  @doc false
  def required_text_member(map, key, allowed, path, reason) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} ->
        case EvidenceValues.exact_bounded_text(value) do
          nil ->
            {nil, [Issue.new(reason, field_path, EvidenceValues.encoded_value(value))]}

          text ->
            if text in allowed do
              {text, []}
            else
              {nil, [Issue.new(reason, field_path, EvidenceValues.encoded_value(value))]}
            end
        end

      {:alias_collision, _key} ->
        {nil, [Issue.new("atom_string_alias_collision", field_path)]}

      _result ->
        {nil, [Issue.new(reason, field_path)]}
    end
  end

  @doc false
  def required_binary_text(map, key, path, reason) do
    field_path = path <> "." <> key

    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} ->
        case EvidenceValues.nonempty_binary_text(value) do
          nil -> {nil, [Issue.new(reason, field_path, EvidenceValues.invalid_text_detail(value))]}
          text -> {text, []}
        end

      {:alias_collision, _key} ->
        {nil, [Issue.new("atom_string_alias_collision", field_path)]}

      _result ->
        {nil, [Issue.new(reason, field_path)]}
    end
  end

  defp required_supported_text?(map, key, expected) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} -> EvidenceValues.exact_bounded_text(value) == expected
      _result -> false
    end
  end

  @doc false
  def covariance_signature_conflict_issues(containers, path, field) do
    containers
    |> Enum.with_index()
    |> Enum.flat_map(fn {container, index} ->
      case covariance_signature(container, field) do
        {:ok, signature} -> [{index, signature}]
        :error -> []
      end
    end)
    |> signature_conflict_issues(path, field)
  end

  defp signature_conflict_issues([], _path, _field), do: []

  defp signature_conflict_issues([{source_index, source_signature} | signatures], path, field) do
    Enum.flat_map(signatures, fn {index, signature} ->
      if signature == source_signature do
        []
      else
        [
          Issue.new(
            covariance_signature_conflict_reason(field),
            covariance_container_path(path, index) <> "." <> field,
            "conflicts_with_" <> covariance_container_name(source_index)
          )
        ]
      end
    end)
  end

  defp covariance_signature(container, field) do
    case EvidenceValues.fetch_public_field(container, field) do
      {:ok, value} -> covariance_signature_value(field, value)
      _result -> :error
    end
  end

  defp covariance_signature_value("covariance_reference_frame", value),
    do: exact_text_signature(:reference_frame, value, @supported_ref_frames)

  defp covariance_signature_value("covariance_epoch", value),
    do: binary_text_signature(:epoch, value)

  defp covariance_signature_value("covariance_unit_contract", value),
    do: unit_contract_signature(value)

  defp covariance_signature_value("covariance_frame_binding", value),
    do: frame_binding_signature(value)

  defp covariance_signature_value("covariance_epoch_binding", value),
    do: epoch_binding_signature(value)

  defp covariance_signature_value(_field, _value), do: :error

  defp exact_text_signature(tag, value, allowed) do
    case EvidenceValues.nonempty_exact_text(value) do
      nil ->
        :error

      text ->
        if is_nil(allowed) or text in allowed do
          {:ok, {tag, text}}
        else
          :error
        end
    end
  end

  defp binary_text_signature(tag, value) do
    case EvidenceValues.nonempty_binary_text(value) do
      nil -> :error
      text -> {:ok, {tag, text}}
    end
  end

  defp unit_contract_signature(contract) do
    with {:ok, declaration} <-
           signature_text_member(contract, "declaration", @supported_unit_declarations),
         {:ok, position_position} <- signature_text(contract, "position_position"),
         {:ok, position_velocity} <- signature_text(contract, "position_velocity"),
         {:ok, velocity_velocity} <- signature_text(contract, "velocity_velocity"),
         {:ok, false} <- signature_false(contract, "mixed_unit_declarations"),
         {:ok, component_order} <- signature_component_order(contract),
         true <- position_position == "km**2",
         true <- position_velocity == "km**2/s",
         true <- velocity_velocity == "km**2/s**2" do
      {:ok, {:unit_contract, declaration, component_order}}
    else
      _error -> :error
    end
  end

  defp frame_binding_signature(binding) do
    with {:ok, source_frame} <-
           signature_text_member(binding, "source_ref_frame", @supported_ref_frames),
         {:ok, covariance_frame} <-
           signature_text_member(binding, "covariance_ref_frame", @supported_ref_frames),
         {:ok, accepted_state_frame} <-
           signature_text_member(binding, "accepted_state_frame", ["earth_inertial_j2000"]),
         {:ok, false} <- signature_false(binding, "conversion_applied"),
         :ok <- signature_optional_true(binding, "matched"),
         true <- source_frame == covariance_frame do
      {:ok, {:frame_binding, source_frame, covariance_frame, accepted_state_frame}}
    else
      _error -> :error
    end
  end

  defp epoch_binding_signature(binding) do
    with {:ok, state_epoch} <- signature_binary_text(binding, "state_epoch"),
         {:ok, covariance_epoch} <- signature_binary_text(binding, "covariance_epoch"),
         {:ok, time_scale} <- signature_text_member(binding, "time_scale", @supported_time_scales),
         {:ok, true} <- signature_true(binding, "matched"),
         :ok <- signature_optional_number(binding, "seconds"),
         :ok <- signature_optional_number(binding, "femtoseconds"),
         true <- state_epoch == covariance_epoch do
      {:ok, {:epoch_binding, state_epoch, covariance_epoch, time_scale}}
    else
      _error -> :error
    end
  end

  defp signature_text_member(map, key, allowed) do
    case signature_text(map, key) do
      {:ok, value} ->
        if value in allowed, do: {:ok, value}, else: :error

      _result ->
        :error
    end
  end

  defp signature_text(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} ->
        case EvidenceValues.nonempty_exact_text(value) do
          nil -> :error
          text -> {:ok, text}
        end

      _result ->
        :error
    end
  end

  defp signature_binary_text(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} ->
        case EvidenceValues.nonempty_binary_text(value) do
          nil -> :error
          text -> {:ok, text}
        end

      _result ->
        :error
    end
  end

  defp signature_false(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, false} -> {:ok, false}
      _result -> :error
    end
  end

  defp signature_true(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, true} -> {:ok, true}
      _result -> :error
    end
  end

  defp signature_optional_true(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, nil} -> :error
      {:ok, true} -> :ok
      :missing -> :ok
      _result -> :error
    end
  end

  defp signature_optional_number(map, key) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} when is_number(value) -> if(Bounds.number?(value), do: :ok, else: :error)
      :missing -> :ok
      _result -> :error
    end
  end

  defp signature_component_order(map) do
    case EvidenceValues.fetch_public_field(map, "component_order") do
      {:ok, value} ->
        if component_order_supported?(value), do: {:ok, @component_order}, else: :error

      _result ->
        :error
    end
  end

  @doc false
  def covariance_signature_conflict_reason("covariance_unit_contract"),
    do: "covariance_unit_contract_conflict"

  def covariance_signature_conflict_reason("covariance_reference_frame"),
    do: "covariance_reference_frame_conflict"

  def covariance_signature_conflict_reason("covariance_epoch"), do: "covariance_epoch_conflict"

  def covariance_signature_conflict_reason("covariance_frame_binding"),
    do: "covariance_frame_binding_conflict"

  def covariance_signature_conflict_reason("covariance_epoch_binding"),
    do: "covariance_epoch_binding_conflict"

  @doc false
  def covariance_container_name(0), do: "quality"
  def covariance_container_name(1), do: "metadata"
  def covariance_container_name(2), do: "provenance"
  def covariance_container_name(_index), do: "evidence_container"

  @doc false
  def covariance_evidence_present?(container) when is_map(container) do
    Enum.any?(@covariance_fields, fn key ->
      case EvidenceValues.fetch_public_field(container, key) do
        {:ok, nil} ->
          false

        {:ok, ""} ->
          false

        {:ok, "not_present"} ->
          key != "covariance_status"

        {:ok, value} when is_atom(value) ->
          EvidenceValues.normalized_value(value) != "not_present" or key != "covariance_status"

        {:ok, _value} ->
          true

        _result ->
          false
      end
    end)
  end

  def covariance_evidence_present?(_container), do: false

  @doc false
  def covariance_matrix_shape(matrix) when is_list(matrix) do
    case Bounds.list_items(matrix, 6) do
      {:ok, rows} ->
        covariance_matrix_rows_shape(rows)

      {:oversize, _rows} ->
        {:error, "expected_6x6_numeric_matrix"}

      {:improper, _rows} ->
        {:error, "expected_proper_6x6_numeric_matrix"}
    end
  end

  def covariance_matrix_shape(_matrix), do: {:error, "expected_6x6_numeric_matrix"}

  defp covariance_matrix_rows_shape(rows) do
    cond do
      Bounds.length_of(rows) != 6 ->
        {:error, "expected_6x6_numeric_matrix"}

      Enum.all?(rows, &covariance_matrix_row?/1) ->
        :ok

      true ->
        {:error, "expected_six_numeric_rows_with_six_numeric_values_each"}
    end
  end

  defp covariance_matrix_row?(row) when is_list(row) do
    case Bounds.list_items(row, 6) do
      {:ok, values} ->
        Bounds.length_of(values) == 6 and Enum.all?(values, &is_number/1)

      _items ->
        false
    end
  end

  defp covariance_matrix_row?(_row), do: false

  @doc false
  def covariance_container_path(path, 0), do: path <> ".quality"
  def covariance_container_path(path, 1), do: path <> ".metadata"
  def covariance_container_path(path, 2), do: path <> ".provenance"
  def covariance_container_path(path, _index), do: path <> ".evidence_container"
end
