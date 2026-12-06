defmodule Orbital.Resources.ResourceFilter.ReportSpec.Checks do
  @moduledoc """
  Checks of `resource_filter_report.v2` beyond the shapes `ResourceFilter.ReportSpec` derives:
  assumptions, input and suppressed candidate rows, and count consistency.
  """

  alias Orbital.Resources.ResourceFilter.ReportCounts

  import Orbital.Artifact.CollectionValidation,
    only: [validate_optional_rows: 4, validate_rows: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      expect_equal: 5,
      expect_optional_field_equals: 6
    ]

  def validate(issues, path, report) do
    issues
    |> validate_assumptions(path, report)
    |> validate_optional_rows(
      path <> ".invalid_resource_summary_inputs",
      Map.get(report, "invalid_resource_summary_inputs"),
      &Orbital.Resources.Contracts.InvalidInputChecks.validate/3
    )
    |> validate_rows(
      path <> ".suppressed_candidates",
      Map.get(report, "suppressed_candidates", []),
      &Orbital.Resources.Contracts.SuppressedCandidateContracts.validate/3
    )
    |> ReportCounts.validate_counts(path, report, "resource")
  end

  defp validate_assumptions(issues, path, report) do
    case Map.get(report, "assumptions") do
      nil ->
        issues

      :null ->
        issues

      assumptions when is_map(assumptions) ->
        issues
        |> expect_equal(
          path <> ".assumptions",
          assumptions,
          "execution_boundary",
          "artifact_only_no_schedule_mutation"
        )
        |> expect_equal(
          path <> ".assumptions",
          assumptions,
          "operator_authority",
          "not_granted_by_resource_filter"
        )
        |> expect_equal(
          path <> ".assumptions",
          assumptions,
          "resource_state_propagation",
          "not_performed"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_filter_policy_fields",
          resource_filter_policy_fields(),
          "must match ResourceFilter policy fields"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_availability_aliases",
          resource_filter_availability_aliases(),
          "must match ResourceFilter resource availability aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_degraded_aliases",
          resource_filter_degraded_aliases(),
          "must match ResourceFilter resource degraded aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_margin_aliases",
          resource_filter_margin_aliases(),
          "must match ResourceFilter resource margin aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_power_margin_source_aliases",
          resource_filter_power_margin_source_aliases(),
          "must match ResourceFilter resource power margin source aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_availability_true_tokens",
          resource_filter_availability_true_tokens(),
          "must match ResourceFilter resource availability true tokens"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "resource_availability_false_tokens",
          resource_filter_availability_false_tokens(),
          "must match ResourceFilter resource availability false tokens"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "provider_direction_aliases",
          resource_filter_provider_direction_aliases(),
          "must match ResourceFilter provider direction aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "station_calendar_direction_aliases",
          resource_filter_station_calendar_direction_aliases(),
          "must match ResourceFilter station calendar direction aliases"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "provider_result_map_value_keys",
          resource_filter_provider_result_map_value_keys(),
          "must match ResourceFilter provider result map value keys"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "candidate_stable_identity_fields",
          resource_filter_candidate_stable_identity_fields(),
          "must match ResourceFilter candidate stable identity fields"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "station_calendar_id_list_fields",
          resource_filter_station_calendar_id_list_fields(),
          "must match ResourceFilter station calendar ID list fields"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "suppression_reasons",
          resource_filter_suppression_reasons(),
          "must match ResourceFilter suppression reasons"
        )
        |> expect_optional_field_equals(
          path <> ".assumptions",
          assumptions,
          "row_review_statuses",
          resource_filter_row_review_statuses(),
          "must match ResourceFilter row review statuses"
        )

      _assumptions ->
        issues
    end
  end

  defp capability_value(key),
    do: Orbital.Resources.ResourceFilter.capabilities() |> Map.fetch!(key)

  defp resource_filter_policy_fields, do: capability_value(:resource_filter_policy_fields)
  defp resource_filter_availability_aliases, do: capability_value(:resource_availability_aliases)
  defp resource_filter_degraded_aliases, do: capability_value(:resource_degraded_aliases)
  defp resource_filter_margin_aliases, do: capability_value(:resource_margin_aliases)

  defp resource_filter_power_margin_source_aliases,
    do: capability_value(:resource_power_margin_source_aliases)

  defp resource_filter_availability_true_tokens,
    do: capability_value(:resource_availability_true_tokens)

  defp resource_filter_availability_false_tokens,
    do: capability_value(:resource_availability_false_tokens)

  defp resource_filter_provider_direction_aliases,
    do: capability_value(:provider_direction_aliases)

  defp resource_filter_station_calendar_direction_aliases,
    do: capability_value(:station_calendar_direction_aliases)

  defp resource_filter_provider_result_map_value_keys,
    do: capability_value(:provider_result_map_value_keys)

  defp resource_filter_candidate_stable_identity_fields,
    do: capability_value(:candidate_stable_identity_fields)

  defp resource_filter_station_calendar_id_list_fields,
    do: capability_value(:station_calendar_id_list_fields)

  defp resource_filter_suppression_reasons, do: capability_value(:suppression_reasons)
  defp resource_filter_row_review_statuses, do: capability_value(:row_review_statuses)
end
