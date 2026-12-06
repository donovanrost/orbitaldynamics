defmodule OrbitalDynamics.Communications.ContactIntent.Spec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_intent.v2",
    family: "contact_intent",
    version: 2,
    nested_contracts: ["approval_requirement.v2", "policy_decision.v2"]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      expect_field_equals: 6,
      expect_optional_non_negative_integer: 4,
      expect_optional_probability: 4,
      expect_optional_type: 5,
      expect_one_of: 5,
      expect_type: 5,
      require_nested: 4,
      validate_interval: 3
    ]

  import Orbital.Artifact.StableIdValidation,
    only: [validate_optional_stable_id_list: 4, validate_stable_ids: 4]

  alias Orbital.Artifact.Catalog
  alias OrbitalDynamics.Communications.ContactIntent
  alias OrbitalDynamics.Communications.SpecFragments.ApprovalRequirements
  alias OrbitalDynamics.Communications.SpecFragments.ApprovalRuleMatches
  alias OrbitalDynamics.Communications.SpecFragments.PolicyDecision
  alias OrbitalDynamics.Contracts.StationCalendarContactCountContracts
  alias OrbitalDynamics.Timeline.Model, as: TimelineModel

  @model_limits {ContactIntent, :model_limits, []}
  @issue_types {TimelineModel, :capabilities, [], :timeline_integrity_issue_types}
  @directions ["downlink", "uplink", "command", "tracking", "health_check"]
  @classifications ["auto_approvable", "operator_review_required", "blocked_by_policy"]

  schema_contract_field()
  field(:id, :stable_id, required: true)
  field(:activity_id, :stable_id, required: true)
  field(:scenario_id, :stable_id, required: true)
  field(:ground_station_id, :stable_id, required: true)
  field(:direction, enum(@directions), required: true)
  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  field(:activity_type, :string)
  field(:spacecraft_id, :stable_id)
  field(:estimated_throughput_mb, :number)
  field(:station_availability, :string)
  field(:station_contention_status, :string)
  field(:station_reservation_id, :stable_id)
  field(:station_reserved_by, :string)
  field(:station_reservation_status, :string)
  field(:schedule_conflict_status, :string)
  field(:source_window_id, :stable_id)
  field(:timeline_id, :stable_id)
  field(:timeline_identity, :map)
  field(:timeline_integrity_issue_count, :integer, min: 0)
  field(:timeline_integrity_issue_types, list_of(enum(@issue_types)))

  # Rows copied from the timeline row: the issue kind is `type` (BUG-C5c-1; the old schema
  # declared a required `issue_type` that no producer emitted and no validator checked).
  field :timeline_integrity_issues, list_of(:object) do
    field(:type, enum(@issue_types), required: true)
  end

  field(:scheduler_handoff, :map)
  field(:approval_status, :string)
  field(:approval_requirements, list_of(nested(ApprovalRequirements)))
  field(:approval_rule_matches, list_of(nested(ApprovalRuleMatches)))
  field(:policy_decision, nested(PolicyDecision))

  field(:model_limits, list_of(enum(@model_limits)))

  # Checks the schema does not declare: capacity evidence, scheduler handoff identity, policy identity
  # and the contact counts the evidence lists imply.
  def semantic_checks(intent, path) do
    []
    |> optional_evidence(path, intent)
    |> model_limits(path, intent)
    |> scheduler_handoff(path, intent)
    |> policy(path, intent)
    |> StationCalendarContactCountContracts.validate(path, intent)
    |> validate_interval(path, intent)
    |> Enum.reverse()
  end

  defp optional_evidence(issues, path, intent) do
    issues
    |> expect_optional_probability(path, intent, "capacity_fraction")
    |> expect_optional_probability(path, intent, "capacity_fraction_min")
    |> expect_optional_probability(path, intent, "capacity_fraction_max")
    |> expect_optional_non_negative_integer(path, intent, "station_calendar_overlap_count")
    |> expect_optional_type(path, intent, "station_calendar_overlap_entry_ids", :list)
    |> validate_optional_stable_id_list(path, intent, "station_calendar_overlap_entry_ids")
    |> expect_optional_non_negative_integer(
      path,
      intent,
      "station_calendar_ambiguous_entry_count"
    )
    |> expect_optional_type(path, intent, "station_calendar_ambiguous_entry_ids", :list)
    |> validate_optional_stable_id_list(path, intent, "station_calendar_ambiguous_entry_ids")
    |> expect_optional_non_negative_integer(
      path,
      intent,
      "station_calendar_reservation_overlap_count"
    )
    |> expect_optional_type(path, intent, "station_calendar_reservation_ids", :list)
    |> validate_optional_stable_id_list(path, intent, "station_calendar_reservation_ids")
  end

  # The report lists the limits sorted; any order is accepted here, as before.
  defp model_limits(issues, path, %{"model_limits" => limits}) when is_list(limits) do
    expected =
      ContactIntent.capabilities().known_limits |> Enum.map(&Atom.to_string/1) |> Enum.sort()

    if Enum.sort(limits) == expected,
      do: issues,
      else: [
        Orbital.Artifact.PrimitiveValidation.error(
          "#{path}.model_limits",
          "must match contact intent model limits"
        )
        | issues
      ]
  end

  defp model_limits(issues, _path, _intent), do: issues

  defp scheduler_handoff(issues, path, %{"scheduler_handoff" => %{} = scheduler_handoff} = intent) do
    issues
    |> require_nested(path <> ".scheduler_handoff", scheduler_handoff, [
      "external_id",
      "activity_type"
    ])
    |> validate_stable_ids(path <> ".scheduler_handoff", scheduler_handoff, ["external_id"])
    |> expect_field_equals(
      path <> ".scheduler_handoff",
      scheduler_handoff,
      "external_id",
      intent["id"],
      "must match contact intent id"
    )
  end

  defp scheduler_handoff(issues, path, %{"scheduler_handoff" => value}) when not is_nil(value),
    do: expect_type(issues, path, %{"scheduler_handoff" => value}, "scheduler_handoff", :map)

  defp scheduler_handoff(issues, _path, _intent), do: issues

  defp policy(issues, path, %{"policy_decision" => %{} = decision} = intent) do
    issues
    |> expect_one_of(path, intent, "approval_status", @classifications)
    |> expect_type(path, intent, "approval_requirements", :list)
    |> expect_type(path, intent, "approval_rule_matches", :list)
    |> approval_requirements(path, intent)
    |> then(
      &Catalog.validate_embedded(&1, path <> ".policy_decision", "policy_decision.v2", decision)
    )
    |> expect_field_equals(
      path <> ".policy_decision",
      decision,
      "classification",
      intent["approval_status"],
      "must match approval_status"
    )
  end

  defp policy(issues, _path, _intent), do: issues

  defp approval_requirements(issues, path, %{"approval_requirements" => requirements} = intent)
       when is_list(requirements) do
    requirements
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = requirement, index}, acc ->
        row_path = "#{path}.approval_requirements[#{index}]"

        acc
        |> Catalog.validate_embedded(row_path, "approval_requirement.v2", requirement)
        |> expect_field_equals(
          row_path,
          requirement,
          "activity_id",
          intent["activity_id"],
          "must match contact intent activity_id"
        )

      {_requirement, _index}, acc ->
        acc
    end)
  end

  defp approval_requirements(issues, _path, _intent), do: issues
end
