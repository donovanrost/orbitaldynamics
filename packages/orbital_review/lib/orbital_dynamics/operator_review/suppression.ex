defmodule OrbitalDynamics.OperatorReview.Suppression do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Suppression.ContactReviewRows,
    as: FamilyContactReviewRows

  alias Orbital.Lineage.Rows
  alias OrbitalDynamics.CampaignEvidence.Families.Suppression.ReviewRows, as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [
      compact_map: 1,
      encode_value: 1,
      first_map: 1,
      matched_policy_escalation: 1,
      non_empty_map: 1,
      review_id: 1,
      stringify_keys: 1
    ]

  def contact_rows(candidates, source) do
    candidates
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {candidate, index} ->
      requirement =
        candidate["approval_requirements"]
        |> first_map()
        |> stringify_keys()

      rule_match =
        candidate["approval_rule_matches"]
        |> first_map()
        |> stringify_keys()

      policy_decision = stringify_keys(candidate["policy_decision"] || %{})
      policy_escalation = candidate |> matched_policy_escalation() |> stringify_keys()

      Rows.build(FamilyContactReviewRows.spec(), candidate, %{
        source: source,
        index: index,
        bound: %{
          requirement: requirement,
          rule_match: rule_match,
          policy_decision: policy_decision,
          policy_escalation: policy_escalation
        }
      })
    end)
  end

  def contact_suppression_action(%{"required_operator_action" => action}) when is_binary(action),
    do: action

  def contact_suppression_action(candidate) do
    if downlink_candidate?(candidate),
      do: "review_suppressed_contact",
      else: "review_suppressed_candidate"
  end

  def contact_suppression_reason(%{
        "suppressed_reason" => "invalid_contact_input",
        "invalid_contact_input_reason" => reason
      })
      when is_binary(reason),
      do: "contact filter invalid input: #{reason}"

  def contact_suppression_reason(%{"suppressed_reason" => reason}) when is_binary(reason),
    do: "contact filter suppressed candidate: #{reason}"

  def contact_suppression_reason(_candidate), do: "contact filter suppressed candidate"

  def resource_rows(candidates),
    do:
      resource_rows(
        candidates,
        "campaign_plan.resource_filter_report.suppressed_candidates"
      )

  def resource_rows(candidates, source) do
    candidates
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {candidate, index} ->
      requirement =
        candidate["approval_requirements"]
        |> first_map()
        |> stringify_keys()

      rule_match =
        candidate["approval_rule_matches"]
        |> first_map()
        |> stringify_keys()

      policy_decision = stringify_keys(candidate["policy_decision"] || %{})
      policy_escalation = candidate |> matched_policy_escalation() |> stringify_keys()

      Rows.build(FamilyReviewRows.spec(), candidate, %{
        source: source,
        index: index,
        bound: %{
          requirement: requirement,
          rule_match: rule_match,
          policy_decision: policy_decision,
          policy_escalation: policy_escalation
        }
      })
    end)
  end

  def invalid_resource_summary_rows(
        rows,
        source \\ "resource_filter_report.invalid_resource_summary_inputs"
      ) do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      resource_summary_id = row["resource_summary_id"] || "invalid_resource_summary:#{index}"
      requirement = row["approval_requirements"] |> first_map() |> stringify_keys()
      rule_match = row["approval_rule_matches"] |> first_map() |> stringify_keys()
      policy_decision = stringify_keys(row["policy_decision"] || %{})
      policy_escalation = row |> matched_policy_escalation() |> stringify_keys()

      %{
        "id" =>
          review_id(["resource_suppression", "invalid_resource_summary", resource_summary_id]),
        "review_type" => "resource_suppression",
        "source" => source,
        "subject_id" => resource_summary_id,
        "spacecraft_id" => row["spacecraft_id"],
        "action" => "review_invalid_resource_filter_summary",
        "required_operator_action" => "review_invalid_resource_filter_summary",
        "approval_status" => row["approval_status"] || "operator_review_required",
        "review_status" => row["review_status"] || "operator_review_required",
        "suppressed_reason" => "invalid_resource_summary_input",
        "reason" =>
          "review invalid resource filter summary #{resource_summary_id}: #{row["invalid_resource_summary_input_reason"]}",
        "resource_blocking_dimension" => "spacecraft_health",
        "invalid_resource_summary_input" => true,
        "invalid_resource_summary_input_reason" => row["invalid_resource_summary_input_reason"],
        "requirement_type" => requirement["requirement_type"],
        "required_authority" =>
          requirement["required_authority"] || policy_escalation["required_authority"],
        "policy_bundle_id" =>
          requirement["policy_bundle_id"] || policy_decision["policy_bundle_id"],
        "rule_id" =>
          requirement["rule_id"] || rule_match["rule_id"] || policy_escalation["rule_id"],
        "escalation_level" =>
          rule_match["escalation_level"] || policy_escalation["escalation_level"],
        "escalation_queue" =>
          rule_match["escalation_queue"] || policy_escalation["escalation_queue"],
        "escalation_role" =>
          rule_match["escalation_role"] || policy_escalation["escalation_role"],
        "sla_s" => rule_match["sla_s"] || policy_escalation["sla_s"],
        "approval_requirements" => row["approval_requirements"],
        "approval_rule_matches" => row["approval_rule_matches"],
        "source_policy_decision" => row["policy_decision"],
        "source_policy_escalation" => non_empty_map(policy_escalation),
        "source_resource_summary" => row["source_resource_summary"],
        "source_resource_suppression" => row
      }
      |> compact_map()
    end)
  end

  def resource_suppression_action(candidate) do
    cond do
      resource_contact_candidate?(candidate) -> "review_suppressed_contact"
      candidate["type"] == "observe" -> "review_suppressed_observation"
      true -> "review_suppressed_candidate"
    end
  end

  defp resource_contact_candidate?(%{"type" => type})
       when type in ["downlink", "tracking", "uplink", "command", "health_check"],
       do: true

  defp resource_contact_candidate?(%{"type" => "planned_contact", "direction" => direction})
       when direction in ["downlink", "tracking", "uplink", "command", "health_check"],
       do: true

  defp resource_contact_candidate?(%{"direction" => direction, "ground_station_id" => station_id})
       when direction in ["downlink", "tracking", "uplink", "command", "health_check"] and
              not is_nil(station_id),
       do: true

  defp resource_contact_candidate?(candidate), do: downlink_candidate?(candidate)

  defp downlink_candidate?(%{"type" => "downlink"}), do: true
  defp downlink_candidate?(%{"type" => "planned_contact", "direction" => "downlink"}), do: true
  defp downlink_candidate?(%{"type" => "tracking"}), do: true
  defp downlink_candidate?(%{"type" => "planned_contact", "direction" => "tracking"}), do: true

  defp downlink_candidate?(%{"direction" => "downlink", "ground_station_id" => station_id})
       when not is_nil(station_id),
       do: true

  defp downlink_candidate?(%{"direction" => "tracking", "ground_station_id" => station_id})
       when not is_nil(station_id),
       do: true

  defp downlink_candidate?(_candidate), do: false

  def resource_suppression_reason(%{"suppressed_reason" => reason}) when is_binary(reason),
    do: "resource filter suppressed candidate: #{reason}"

  def resource_suppression_reason(_candidate), do: "resource filter suppressed candidate"

  defp provider_result_values(result) when is_binary(result) do
    result
    |> String.trim()
    |> case do
      "" -> []
      value -> [value]
    end
  end

  defp provider_result_values(values) when is_list(values) do
    values
    |> Enum.flat_map(&provider_result_values/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  defp provider_result_values(%{} = result) do
    Enum.flat_map(provider_result_map_value_keys(), fn key ->
      result
      |> Map.get(key)
      |> provider_result_values()
    end)
  end

  defp provider_result_values(nil), do: []

  defp provider_result_values(result) when is_atom(result) do
    result
    |> Atom.to_string()
    |> provider_result_values()
  end

  defp provider_result_values(result)
       when is_integer(result) or is_float(result) or is_boolean(result),
       do: [encode_value(result)]

  defp provider_result_values(_result), do: []

  def provider_result_artifact_value(nil), do: nil

  def provider_result_artifact_value(result) when is_binary(result) do
    case String.trim(result) do
      "" -> nil
      _value -> result
    end
  end

  def provider_result_artifact_value(results) when is_list(results) do
    case provider_result_values(results) do
      [] -> nil
      values -> Enum.join(values, ",")
    end
  end

  def provider_result_artifact_value(%{} = result) do
    case provider_result_values(result) do
      [] -> nil
      values -> Enum.join(values, ",")
    end
  end

  def provider_result_artifact_value(result) when is_integer(result),
    do: Integer.to_string(result)

  def provider_result_artifact_value(result) when is_float(result), do: Float.to_string(result)
  def provider_result_artifact_value(result) when is_boolean(result), do: Atom.to_string(result)

  def provider_result_artifact_value(result) when is_atom(result) do
    result
    |> Atom.to_string()
    |> provider_result_artifact_value()
  end

  def provider_result_artifact_value(_result), do: nil

  defp provider_result_map_value_keys do
    ~w(result results outcome outcomes status state disposition provider_result provider_results provider_outcome provider_outcomes provider_status provider_state provider_code code reason reasons message messages error errors details metadata provider diagnostics)
  end
end
