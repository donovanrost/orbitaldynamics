defmodule Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Support do
  @moduledoc """
  Projection actions, key tokens and bounded entry helpers shared by the evidence scans.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.Issue
  alias Orbital.OrbitData.CovarianceRules
  alias Orbital.OrbitData.CovarianceStateChecks
  alias Orbital.OrbitData.EvidenceSpec
  alias Orbital.OrbitData.EvidenceValues
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.Preflight
  alias Orbital.CampaignEvidence.CandidateRefresh.AcceptedStateEvidence.ProjectionSpec

  @known_fields ProjectionSpec.encoding_projection_field_set()
  @build_encoding_unsafe_reasons ProjectionSpec.build_encoding_unsafe_reasons()
  @max_encoding_projection_paths ProjectionSpec.max_encoding_projection_paths()
  @max_list_entries EvidenceSpec.max_list_entries()
  @max_map_entries EvidenceSpec.max_map_entries()
  @supported_time_scales EvidenceSpec.supported_time_scales()

  @doc false
  def state_summary(%{} = state, index) do
    path = "$.accepted_planning_state.spacecraft_states[#{index}]"
    quality = EvidenceValues.map_field(state, "quality")
    metadata = EvidenceValues.map_field(state, "metadata")
    provenance = EvidenceValues.map_field(state, "provenance")

    covariance_evidence_present? =
      CovarianceRules.covariance_evidence_present?(quality) or
        CovarianceRules.covariance_evidence_present?(metadata) or
        CovarianceRules.covariance_evidence_present?(provenance)

    issues =
      CovarianceStateChecks.state_container_shape_issues(state, path) ++
        state_epoch_seconds_issues(state, path, index) ++
        CovarianceStateChecks.state_covariance_partial_issues(
          state,
          path,
          covariance_evidence_present?
        ) ++
        CovarianceStateChecks.state_covariance_reference_frame_issues(
          [quality, metadata, provenance],
          path
        ) ++
        CovarianceStateChecks.state_covariance_status_issues(
          [quality, metadata, provenance],
          path
        ) ++
        CovarianceStateChecks.state_covariance_component_order_issues(
          [quality, metadata, provenance],
          path
        ) ++
        CovarianceStateChecks.state_covariance_matrix_issues(
          [quality, metadata, provenance],
          path
        ) ++
        CovarianceStateChecks.state_covariance_unit_issues([quality, metadata, provenance], path) ++
        state_covariance_binding_issues(state, [quality, metadata, provenance], path) ++
        CovarianceStateChecks.state_covariance_numerical_issues(
          [quality, metadata, provenance],
          path
        ) ++
        CovarianceStateChecks.state_covariance_propagation_issues(
          [quality, metadata, provenance],
          path
        )

    %{
      covariance_evidence_present?: covariance_evidence_present?,
      issues: issues
    }
  end

  def state_summary(_state, index) do
    %{
      covariance_evidence_present?: false,
      issues: [
        Issue.new(
          "invalid_spacecraft_state_shape",
          "$.accepted_planning_state.spacecraft_states[#{index}]"
        )
      ]
    }
  end

  defp state_epoch_seconds_issues(state, path, index) do
    {_status, _value, issues} =
      state_epoch_seconds_result(state, path, [
        "spacecraft_states",
        index,
        "epoch",
        "seconds"
      ])

    issues
  end

  defp state_covariance_binding_issues(state, containers, path) do
    binding_issues =
      containers
      |> Enum.with_index()
      |> Enum.flat_map(fn {container, index} ->
        container_path = CovarianceRules.covariance_container_path(path, index)

        CovarianceStateChecks.frame_binding_field_issues(state, container, container_path) ++
          CovarianceStateChecks.epoch_field_issues(state, container, container_path) ++
          epoch_binding_field_issues(state, container, container_path, path)
      end)

    binding_issues ++
      CovarianceRules.covariance_signature_conflict_issues(containers, path, "covariance_epoch") ++
      CovarianceRules.covariance_signature_conflict_issues(
        containers,
        path,
        "covariance_frame_binding"
      ) ++
      CovarianceRules.covariance_signature_conflict_issues(
        containers,
        path,
        "covariance_epoch_binding"
      )
  end

  defp epoch_binding_field_issues(state, container, container_path, state_path) do
    field_path = container_path <> ".covariance_epoch_binding"

    case EvidenceValues.fetch_public_field(container, "covariance_epoch_binding") do
      {:ok, nil} ->
        []

      {:ok, %{} = binding} ->
        epoch_binding_issues(state, container, binding, field_path, state_path)

      {:ok, _binding} ->
        [Issue.new("invalid_covariance_epoch_binding_shape", field_path)]

      {:alias_collision, _key} ->
        [Issue.new("atom_string_alias_collision", field_path)]

      _result ->
        []
    end
  end

  defp epoch_binding_issues(state, container, binding, path, state_path) do
    numeric_issues =
      Enum.flat_map(["seconds", "femtoseconds"], fn field ->
        result = state_epoch_seconds_result(state, state_path, nil, field)
        CovarianceRules.optional_numeric_epoch_issues(binding, result, path, field)
      end)

    {state_epoch_text, state_epoch_issues} =
      CovarianceRules.required_binary_text(
        binding,
        "state_epoch",
        path,
        "invalid_covariance_epoch_binding_shape"
      )

    {covariance_epoch_text, covariance_epoch_issues} =
      CovarianceRules.required_binary_text(
        binding,
        "covariance_epoch",
        path,
        "invalid_covariance_epoch_binding_shape"
      )

    {_time_scale, time_scale_issues} =
      CovarianceRules.required_text_member(
        binding,
        "time_scale",
        @supported_time_scales,
        path,
        "invalid_covariance_epoch_binding_shape"
      )

    covariance_epoch =
      EvidenceValues.field(container, "covariance_epoch") |> EvidenceValues.nonempty_binary_text()

    []
    |> Kernel.++(state_epoch_issues)
    |> Kernel.++(covariance_epoch_issues)
    |> Kernel.++(time_scale_issues)
    |> Kernel.++(
      CovarianceRules.required_true_value_issues(
        binding,
        "matched",
        path,
        "covariance_epoch_mismatch"
      )
    )
    |> Kernel.++(numeric_issues)
    |> Issue.maybe(
      is_binary(state_epoch_text) and is_binary(covariance_epoch_text) and
        state_epoch_text != covariance_epoch_text,
      "covariance_epoch_mismatch",
      path <> ".covariance_epoch"
    )
    |> Issue.maybe(
      is_binary(covariance_epoch_text) and is_binary(covariance_epoch) and
        covariance_epoch_text != covariance_epoch,
      "covariance_epoch_mismatch",
      path <> ".covariance_epoch"
    )
  end

  @doc false
  def projection_action_sort_key(%{} = action) do
    {Map.get(action, "scope"), Map.get(action, "action"), Map.get(action, "segments", [])}
  end

  @doc false
  def accepted_state_encoding_projection_paths(issues, incoming_paths) do
    paths =
      issues
      |> Enum.flat_map(fn
        %{"reason" => reason, "path" => path} ->
          if reason in @build_encoding_unsafe_reasons and accepted_state_encoding_path?(path) do
            [path]
          else
            []
          end

        _issue ->
          []
      end)
      |> Kernel.++(incoming_paths)
      |> Enum.uniq()
      |> Enum.sort()

    if Bounds.length_of(paths) > @max_encoding_projection_paths do
      ["$.accepted_planning_state"]
    else
      paths
    end
  end

  @doc false
  def accepted_state_encoding_path?(path) when is_binary(path) do
    path == "$.accepted_planning_state" or
      String.starts_with?(path, "$.accepted_planning_state.") or
      path == "$.candidate_refresh.accepted_planning_state" or
      String.starts_with?(path, "$.candidate_refresh.accepted_planning_state.")
  end

  def accepted_state_encoding_path?(_path), do: false

  @doc false
  def delete_action(nil, _segments), do: nil
  def delete_action(scope, []), do: safe_project_action(scope)
  def delete_action(scope, segments), do: projection_action(scope, "delete", segments)

  @doc false
  def sanitize_map_action(nil, _segments), do: nil

  def sanitize_map_action(scope, segments),
    do: projection_action(scope, "sanitize_map", segments)

  @doc false
  def safe_project_action(nil), do: nil
  def safe_project_action(scope), do: projection_action(scope, "safe_project", [])

  @doc false
  def projection_action(scope, action, segments)
      when scope in ["accepted_planning_state", "candidate_refresh"] and is_list(segments) do
    %{"scope" => scope, "action" => action, "segments" => segments}
  end

  def projection_action(_scope, _action, _segments), do: nil

  @doc false
  def get_in_fields(value, []), do: value

  def get_in_fields(%{} = map, [key | rest]) do
    case EvidenceValues.fetch_public_field(map, key) do
      {:ok, value} -> get_in_fields(value, rest)
      _result -> nil
    end
  end

  def get_in_fields(_value, _keys), do: nil

  defp state_epoch_seconds_result(state, path, projection_segments, field \\ "seconds") do
    epoch_path = path <> ".epoch"

    case EvidenceValues.fetch_public_field(state, "epoch") do
      {:ok, %{} = epoch} ->
        state_epoch_seconds_field_result(epoch, epoch_path, projection_segments, field)

      {:ok, nil} ->
        {:invalid, nil, [Issue.new("invalid_state_epoch_shape", epoch_path, "nil")]}

      {:ok, value} ->
        {:invalid, nil,
         [Issue.new("invalid_state_epoch_shape", epoch_path, EvidenceValues.encoded_value(value))]}

      {:alias_collision, _key} ->
        {:invalid, nil, [Issue.new("atom_string_alias_collision", epoch_path)]}

      _result ->
        {:missing, nil, []}
    end
  end

  defp state_epoch_seconds_field_result(epoch, epoch_path, projection_segments, field) do
    field_path = epoch_path <> "." <> field

    case EvidenceValues.fetch_public_field(epoch, field) do
      {:ok, value} ->
        state_epoch_seconds_value_result(value, field_path, projection_segments)

      {:alias_collision, _key} ->
        {:invalid, nil, [Issue.new("atom_string_alias_collision", field_path)]}

      _result ->
        {:missing, nil, []}
    end
  end

  defp state_epoch_seconds_value_result(value, path, _projection_segments)
       when is_integer(value) do
    if Bounds.integer?(value) do
      {:present, value, []}
    else
      {:invalid, nil, [Issue.new("invalid_state_epoch_seconds_shape", path, "oversize_integer")]}
    end
  end

  defp state_epoch_seconds_value_result(value, path, _projection_segments) when is_float(value) do
    if Bounds.number?(value) do
      {:present, value, []}
    else
      {:invalid, nil, [Issue.new("invalid_state_epoch_seconds_shape", path, "invalid_float")]}
    end
  end

  defp state_epoch_seconds_value_result(nil, path, _projection_segments),
    do: {:invalid, nil, [Issue.new("invalid_state_epoch_seconds_shape", path, "nil")]}

  defp state_epoch_seconds_value_result("", path, _projection_segments),
    do: {:invalid, nil, [Issue.new("invalid_state_epoch_seconds_shape", path, "empty")]}

  defp state_epoch_seconds_value_result(value, path, projection_segments) do
    issues =
      [Issue.new("invalid_state_epoch_seconds_shape", path, EvidenceValues.encoded_value(value))] ++
        state_epoch_seconds_encoding_issues(value, path, projection_segments)

    {:invalid, nil, issues}
  end

  defp state_epoch_seconds_encoding_issues(value, path, projection_segments)
       when is_list(value) do
    projection_action = delete_action("accepted_planning_state", projection_segments || [])

    case Bounds.list_items(value, @max_list_entries) do
      {:ok, _items} ->
        []

      {:oversize, _items} ->
        [
          Issue.new(
            "accepted_state_evidence_shape_oversize",
            path,
            "max_list_entries_exceeded",
            projection_action
          )
        ]

      {:improper, _items} ->
        [
          Issue.new(
            "accepted_state_evidence_improper_list_shape",
            path,
            nil,
            projection_action
          )
        ]
    end
  end

  defp state_epoch_seconds_encoding_issues(value, path, projection_segments) do
    projection_action = delete_action("accepted_planning_state", projection_segments || [])

    case Preflight.scalar_shape_issues(value, path, projection_action) do
      [] -> []
      issues -> issues
    end
  end

  @doc false
  def bounded_entries(%{} = map) do
    entries =
      if map_size(map) > @max_map_entries do
        deterministic_known_entries(map)
      else
        Map.to_list(map)
      end

    Enum.sort_by(entries, fn {key, _value} -> key_sort_token(key) end)
  end

  @doc false
  def path_for(path, key) do
    case key_token(key) do
      {:ok, key_name} -> path <> "." <> key_name
      {:error, _reason} -> path <> ".unsupported_key"
    end
  end

  defp key_shape_token(key) do
    case key_token(key) do
      {:ok, key_name} -> key_name
      {:error, reason} -> reason
    end
  end

  defp key_sort_token(key), do: {Bounds.key_form(key), key_shape_token(key)}

  @doc false
  def key_token(key) when is_binary(key) do
    case EvidenceValues.bounded_binary(key) do
      {:ok, key} -> {:ok, key}
      {:error, reason} -> {:error, reason}
    end
  end

  def key_token(key) when is_atom(key) do
    case atom_key_token(key) do
      nil -> {:error, "unsupported_accepted_state_evidence_atom_key"}
      key_name -> {:ok, key_name}
    end
  end

  def key_token(_key), do: {:error, "unsupported_accepted_state_evidence_key"}

  @doc false
  def alias_key_token(key) when is_binary(key) do
    case EvidenceValues.bounded_binary(key) do
      {:ok, key} -> {:ok, key}
      {:error, reason} -> {:error, reason}
    end
  end

  def alias_key_token(key) when is_atom(key) do
    case atom_key_token(key) do
      nil -> {:error, "unsupported_accepted_state_evidence_atom_key"}
      key_name -> {:ok, key_name}
    end
  end

  def alias_key_token(_key), do: {:error, "unsupported_accepted_state_evidence_key"}

  @doc """
  The atom for a known projection field, or nil when the field is unknown or its atom has
  never been created (so no map can carry it).
  """
  def atom_for_key(key) when is_binary(key) do
    if MapSet.member?(@known_fields, key), do: existing_atom(key)
  end

  def atom_for_key(_key), do: nil

  @doc false
  def atom_key_token(key) when is_atom(key) do
    token = Atom.to_string(key)
    if MapSet.member?(@known_fields, token), do: token
  end

  def atom_key_token(_key), do: nil

  defp existing_atom(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> nil
  end

  defp deterministic_known_entries(%{} = map) do
    Enum.flat_map(ProjectionSpec.encoding_projection_fields(), fn field ->
      string_entries =
        if Map.has_key?(map, field), do: [{field, Map.fetch!(map, field)}], else: []

      atom_key = atom_for_key(field)

      atom_entries =
        if atom_key != nil and Map.has_key?(map, atom_key),
          do: [{atom_key, Map.fetch!(map, atom_key)}],
          else: []

      string_entries ++ atom_entries
    end)
  end
end
