defmodule OrbitalDynamics.CampaignPlanner.DownlinkObjectiveRequirements do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    DownlinkActivityNormalization,
    DownlinkCompletionCandidates,
    PriorActivityContext,
    ScalarValues
  }

  @objective_types ["downlink_completion", "required_downlink_completion"]

  def required_contacts(objective, prior_plan) do
    case objective do
      %{"objectives" => _objectives} = mission_state ->
        case objectives(mission_state) do
          [] ->
            max(1, planned_count(prior_plan, nil))

          objectives ->
            objectives
            |> Enum.map(&required_contacts(&1, prior_plan))
            |> Enum.sum()
        end

      %{} = objective ->
        case required_contact_count(objective) do
          value when is_number(value) -> normalize_required_contact_count(value)
          _value -> max(1, planned_count(prior_plan, nil))
        end

      _objective ->
        max(1, planned_count(prior_plan, nil))
    end
  end

  def required_mb(%{} = objective) do
    objective
    |> ScalarValues.objective_number_from_fields([
      "required_downlink_mb",
      "target_downlink_mb",
      "downlink_requirement_mb",
      "required_throughput_mb",
      "required_volume_mb",
      "required_data_volume_mb",
      "target_volume_mb",
      "target_data_volume_mb",
      "min_downlink_mb"
    ])
    |> case do
      value when is_number(value) -> max(value * 1.0, 0.0)
      _value -> nil
    end
  end

  def required_mb(_objective), do: nil

  def objectives(mission_state) do
    mission_state
    |> Map.get("objectives", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.filter(fn
      %{"type" => type} when type in @objective_types -> true
      _objective -> false
    end)
  end

  def objective?(mission_state) do
    mission_state
    |> Map.get("objectives", [])
    |> Enum.any?(fn
      %{"type" => type} when type in @objective_types -> true
      _objective -> false
    end)
  end

  def planned_count(prior_plan, objective) do
    prior_plan
    |> PriorActivityContext.activities()
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.count(
      &(DownlinkActivityNormalization.downlink?(&1) and
          DownlinkCompletionCandidates.event_match?(&1, objective || %{}))
    )
  end

  def planned_mb(prior_plan_or_activities, objective) do
    prior_plan_or_activities
    |> PriorActivityContext.activities()
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.filter(
      &(DownlinkActivityNormalization.downlink?(&1) and
          DownlinkCompletionCandidates.event_match?(&1, objective || %{}))
    )
    |> Enum.map(&DownlinkActivityNormalization.activity_mb/1)
    |> Enum.sum()
  end

  defp required_contact_count(objective) do
    explicit =
      objective
      |> ScalarValues.objective_number_from_fields([
        "required_contacts",
        "required_contact_count",
        "expected_contact_count",
        "required_downlink_contacts",
        "required_downlink_contact_count",
        "target_contact_count",
        "target_downlink_contact_count",
        "min_contact_count",
        "minimum_contact_count"
      ])

    cond do
      is_number(explicit) ->
        explicit

      contact_count = required_contact_identity_count(objective) ->
        contact_count

      true ->
        nil
    end
  end

  defp required_contact_identity_count(objective) do
    [
      objective["required_downlink_contact_ids"],
      objective["required_downlink_contact_id"],
      objective["required_contact_ids"],
      objective["required_contact_id"],
      objective["expected_contact_ids"],
      objective["expected_contact_id"],
      objective["contacts"],
      objective["downlink_contacts"]
    ]
    |> Enum.flat_map(&required_contact_identities(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> case do
      [] -> nil
      contacts -> length(contacts)
    end
  end

  defp required_contact_identities(values) when is_list(values) do
    Enum.flat_map(values, &required_contact_identities(&1))
  end

  defp required_contact_identities(%{} = contact) do
    contact = Encoding.stringify_keys(contact)

    [
      contact["contact_id"],
      contact["downlink_activity_id"],
      contact["activity_id"],
      contact["id"]
    ]
  end

  defp required_contact_identities(value) do
    [Encoding.encode_value(value)]
  end

  defp normalize_required_contact_count(count) when is_number(count) do
    if count == trunc(count), do: trunc(count), else: count
  end
end
