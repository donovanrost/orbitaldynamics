defmodule OrbitalDynamics.Timeline.CadenceImportPolicy do
  @moduledoc false

  @statuses ~w(invalid missing not_applicable present)

  def statuses, do: @statuses

  def normalize(%{"cadence_import" => %{} = cadence_import} = activity) do
    Map.put(
      activity,
      "cadence_import",
      canonical_cadence_import(cadence_import)
    )
  end

  def normalize(activity), do: activity

  def cadence_import(%{"cadence_import" => cadence_import} = activity)
      when is_map(cadence_import) do
    if invalid_cadence_import?(activity), do: %{}, else: cadence_import
  end

  def cadence_import(_activity), do: %{}

  def invalid_cadence_import?(%{"cadence_import" => cadence_import}),
    do: cadence_import_issue(cadence_import) != nil

  def invalid_cadence_import?(_activity), do: false

  def invalid_cadence_import_context(%{"cadence_import" => cadence_import})
      when not is_map(cadence_import) do
    %{
      "invalid_cadence_import" => true,
      "invalid_cadence_import_reason" => "cadence_import_must_be_object",
      "source_cadence_import" => %{
        "invalid_import_shape" => Orbital.Artifact.Encoding.encode_scalar(cadence_import)
      }
    }
  end

  def invalid_cadence_import_context(%{"cadence_import" => cadence_import})
      when is_map(cadence_import) do
    case cadence_import_issue(cadence_import) do
      nil ->
        %{}

      reason ->
        %{
          "invalid_cadence_import" => true,
          "invalid_cadence_import_reason" => reason,
          "source_cadence_import" => cadence_import
        }
    end
  end

  def invalid_cadence_import_context(_activity), do: %{}

  def cadence_import_issue(cadence_import)
      when not is_map(cadence_import),
      do: "cadence_import_must_be_object"

  def cadence_import_issue(cadence_import) do
    cond do
      cadence_import_external_id_issue?(cadence_import) ->
        "invalid_cadence_import_external_id"

      cadence_import_adapter_context?(cadence_import) and
          missing_cadence_import_trust_boundary?(cadence_import) ->
        "missing_cadence_import_trust_boundary"

      true ->
        nil
    end
  end

  def drop_invalid_activity_context_cadence_import(context, activity) do
    if invalid_cadence_import?(activity),
      do: Map.delete(context, "cadence_import"),
      else: context
  end

  defp canonical_cadence_import(cadence_import) do
    cadence_import
    |> Map.drop(cadence_import_alias_keys())
    |> OrbitalDynamics.Activity.Normalize.put_new_present(
      "external_id",
      first_present_cadence_import_value(cadence_import, [
        "external_id",
        "id",
        "cadence_id",
        "external_ref",
        "external_reference"
      ])
    )
    |> OrbitalDynamics.Activity.Normalize.put_new_present(
      "activity_type",
      first_present_cadence_import_value(cadence_import, [
        "activity_type",
        "type",
        "import_type",
        "cadence_import_type"
      ])
    )
    |> OrbitalDynamics.Activity.Normalize.put_new_present(
      "schema_contract",
      first_present_cadence_import_value(cadence_import, [
        "schema_contract",
        "contract",
        "schema",
        "artifact_contract"
      ])
    )
    |> OrbitalDynamics.Activity.Normalize.put_new_present(
      "trust_boundary",
      first_present_cadence_import_value(cadence_import, ["trust_boundary"])
    )
  end

  defp first_present_cadence_import_value(cadence_import, keys) do
    Enum.find_value(keys, fn key ->
      case Map.get(cadence_import, key) do
        value when value in [nil, ""] -> nil
        value -> value
      end
    end)
  end

  defp cadence_import_alias_keys do
    ~w(
      external_id
      id
      cadence_id
      external_ref
      external_reference
      activity_type
      type
      import_type
      cadence_import_type
      schema_contract
      contract
      schema
      artifact_contract
      trust_boundary
    )
  end

  defp cadence_import_external_id_issue?(cadence_import) do
    case Map.get(cadence_import, "external_id") do
      value when value in [nil, ""] ->
        false

      value when is_binary(value) ->
        not OrbitalDynamics.Activity.Normalize.stable_activity_id?(value)

      _value ->
        true
    end
  end

  defp cadence_import_adapter_context?(cadence_import) do
    Enum.any?(["provider", "adapter", "adapter_version"], &Map.has_key?(cadence_import, &1))
  end

  defp missing_cadence_import_trust_boundary?(cadence_import) do
    case Map.get(cadence_import, "trust_boundary") ||
           get_in(cadence_import, ["provenance", "trust_boundary"]) do
      value when is_binary(value) and value != "" -> false
      _value -> true
    end
  end
end
