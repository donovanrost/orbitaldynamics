defmodule Orbital.Activity.Timeline.SchedulerHandoffPolicy do
  @moduledoc false

  @statuses ~w(invalid missing not_applicable present)

  def statuses, do: @statuses

  def normalize(%{"scheduler_handoff" => %{} = scheduler_handoff} = activity) do
    Map.put(
      activity,
      "scheduler_handoff",
      canonical_scheduler_handoff(scheduler_handoff)
    )
  end

  def normalize(activity), do: activity

  def scheduler_handoff(%{"scheduler_handoff" => scheduler_handoff} = activity)
      when is_map(scheduler_handoff) do
    if invalid_scheduler_handoff?(activity), do: %{}, else: scheduler_handoff
  end

  def scheduler_handoff(_activity), do: %{}

  def invalid_scheduler_handoff?(%{"scheduler_handoff" => scheduler_handoff}),
    do: scheduler_handoff_issue(scheduler_handoff) != nil

  def invalid_scheduler_handoff?(_activity), do: false

  def invalid_scheduler_handoff_context(%{"scheduler_handoff" => scheduler_handoff})
      when not is_map(scheduler_handoff) do
    %{
      "invalid_scheduler_handoff" => true,
      "invalid_scheduler_handoff_reason" => "scheduler_handoff_must_be_object",
      "source_scheduler_handoff" => %{
        "invalid_import_shape" => Orbital.Artifact.Encoding.encode_scalar(scheduler_handoff)
      }
    }
  end

  def invalid_scheduler_handoff_context(%{"scheduler_handoff" => scheduler_handoff})
      when is_map(scheduler_handoff) do
    case scheduler_handoff_issue(scheduler_handoff) do
      nil ->
        %{}

      reason ->
        %{
          "invalid_scheduler_handoff" => true,
          "invalid_scheduler_handoff_reason" => reason,
          "source_scheduler_handoff" => scheduler_handoff
        }
    end
  end

  def invalid_scheduler_handoff_context(_activity), do: %{}

  def scheduler_handoff_issue(scheduler_handoff)
      when not is_map(scheduler_handoff),
      do: "scheduler_handoff_must_be_object"

  def scheduler_handoff_issue(scheduler_handoff) do
    cond do
      scheduler_handoff_external_id_issue?(scheduler_handoff) ->
        "invalid_scheduler_handoff_external_id"

      scheduler_handoff_adapter_context?(scheduler_handoff) and
          missing_scheduler_handoff_trust_boundary?(scheduler_handoff) ->
        "missing_scheduler_handoff_trust_boundary"

      true ->
        nil
    end
  end

  def drop_invalid_activity_context_scheduler_handoff(context, activity) do
    if invalid_scheduler_handoff?(activity),
      do: Map.delete(context, "scheduler_handoff"),
      else: context
  end

  defp canonical_scheduler_handoff(scheduler_handoff) do
    scheduler_handoff
    |> Map.drop(scheduler_handoff_alias_keys())
    |> Orbital.Activity.Timeline.Normalize.put_new_present(
      "external_id",
      first_present_scheduler_handoff_value(scheduler_handoff, [
        "external_id",
        "id",
        "scheduler_handoff_id",
        "external_ref",
        "external_reference"
      ])
    )
    |> Orbital.Activity.Timeline.Normalize.put_new_present(
      "activity_type",
      first_present_scheduler_handoff_value(scheduler_handoff, [
        "activity_type",
        "type",
        "import_type",
        "scheduler_handoff_type"
      ])
    )
    |> Orbital.Activity.Timeline.Normalize.put_new_present(
      "schema_contract",
      first_present_scheduler_handoff_value(scheduler_handoff, [
        "schema_contract",
        "contract",
        "schema",
        "artifact_contract"
      ])
    )
    |> Orbital.Activity.Timeline.Normalize.put_new_present(
      "trust_boundary",
      first_present_scheduler_handoff_value(scheduler_handoff, ["trust_boundary"])
    )
  end

  defp first_present_scheduler_handoff_value(scheduler_handoff, keys) do
    Enum.find_value(keys, fn key ->
      case Map.get(scheduler_handoff, key) do
        value when value in [nil, ""] -> nil
        value -> value
      end
    end)
  end

  defp scheduler_handoff_alias_keys do
    ~w(
      external_id
      id
      scheduler_handoff_id
      external_ref
      external_reference
      activity_type
      type
      import_type
      scheduler_handoff_type
      schema_contract
      contract
      schema
      artifact_contract
      trust_boundary
    )
  end

  defp scheduler_handoff_external_id_issue?(scheduler_handoff) do
    case Map.get(scheduler_handoff, "external_id") do
      value when value in [nil, ""] ->
        false

      value when is_binary(value) ->
        not Orbital.Activity.Timeline.Normalize.stable_activity_id?(value)

      _value ->
        true
    end
  end

  defp scheduler_handoff_adapter_context?(scheduler_handoff) do
    Enum.any?(["provider", "adapter", "adapter_version"], &Map.has_key?(scheduler_handoff, &1))
  end

  defp missing_scheduler_handoff_trust_boundary?(scheduler_handoff) do
    case Map.get(scheduler_handoff, "trust_boundary") ||
           get_in(scheduler_handoff, ["provenance", "trust_boundary"]) do
      value when is_binary(value) and value != "" -> false
      _value -> true
    end
  end
end
