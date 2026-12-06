defmodule OrbitalDynamics.Contracts.CampaignPlanActivitySchedulerHandoffContracts do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  alias Orbital.Artifact.StableIdValidation

  @activity_type_mappings [
    {"observe", "observation"},
    {"downlink", "contact"},
    {"command", "command"},
    {"tracking", "contact"},
    {"health_check", "contact"}
  ]

  def activity_type_mappings, do: @activity_type_mappings

  def validate(issues, path, activity) when is_map(activity) do
    issues
    |> require_fields(
      path,
      activity,
      required_envelope_fields(activity, activity["scheduler_handoff"])
    )
    |> validate_envelope(path, activity, Map.fetch(activity, "scheduler_handoff"))
  end

  defp required_envelope_fields(%{"type" => "downlink"}, _envelope), do: []
  # A present value of the wrong type is reported by the spec; only absence is added here.
  defp required_envelope_fields(_activity, envelope) when is_list(envelope), do: []
  defp required_envelope_fields(_activity, _envelope), do: ["scheduler_handoff"]

  defp validate_envelope(issues, _path, _activity, :error), do: issues

  defp validate_envelope(issues, path, activity, {:ok, %{} = scheduler_handoff}) do
    issues
    |> validate_nested_requirements(path, activity, scheduler_handoff)
    |> validate_activity_type(path, scheduler_handoff)
    |> validate_activity_type_mapping(path, activity, scheduler_handoff)
    |> validate_external_identity(path, activity, scheduler_handoff)
  end

  # A null envelope is reported by the spec (`is required`); the checks only add to it.
  defp validate_envelope(issues, _path, _activity, {:ok, value}) when value in [nil, :null],
    do: issues

  defp validate_envelope(issues, _path, %{"type" => "downlink"}, {:ok, _value}),
    do: issues

  defp validate_envelope(issues, path, _activity, {:ok, _value}) do
    [error(path <> ".scheduler_handoff", "must be a map") | issues]
  end

  defp validate_nested_requirements(issues, _path, %{"type" => "downlink"}, _scheduler_handoff),
    do: issues

  defp validate_nested_requirements(issues, path, _activity, scheduler_handoff) do
    issues
    |> require_fields(path <> ".scheduler_handoff", scheduler_handoff, [
      "external_id",
      "activity_type"
    ])
    |> StableIdValidation.validate_stable_ids(path <> ".scheduler_handoff", scheduler_handoff, [
      "external_id"
    ])
  end

  defp validate_activity_type(issues, path, scheduler_handoff) do
    case Map.fetch(scheduler_handoff, "activity_type") do
      :error ->
        issues

      {:ok, activity_type} when is_binary(activity_type) ->
        if String.trim(activity_type) == "",
          do: [
            error(path <> ".scheduler_handoff.activity_type", "must be a non-empty string")
            | issues
          ],
          else: issues

      {:ok, _activity_type} ->
        [error(path <> ".scheduler_handoff.activity_type", "must be a string") | issues]
    end
  end

  defp validate_activity_type_mapping(issues, path, activity, scheduler_handoff) do
    expected_type =
      @activity_type_mappings
      |> List.keyfind(Map.get(activity, "type"), 0)
      |> case do
        {_activity_type, scheduler_handoff_type} -> scheduler_handoff_type
        nil -> nil
      end

    actual_type = Map.get(scheduler_handoff, "activity_type")

    if is_binary(expected_type) and is_binary(actual_type) and String.trim(actual_type) != "" and
         actual_type != expected_type do
      [
        error(
          path <> ".scheduler_handoff.activity_type",
          "must equal #{inspect(expected_type)} for #{Map.get(activity, "type")} activity"
        )
        | issues
      ]
    else
      issues
    end
  end

  defp validate_external_identity(issues, path, activity, scheduler_handoff) do
    activity_id = Map.get(activity, "id")
    external_id = Map.get(scheduler_handoff, "external_id")

    if StableIdValidation.valid?(activity_id) and StableIdValidation.valid?(external_id) and
         external_id != activity_id do
      [error(path <> ".scheduler_handoff.external_id", "must match activity id") | issues]
    else
      issues
    end
  end
end
