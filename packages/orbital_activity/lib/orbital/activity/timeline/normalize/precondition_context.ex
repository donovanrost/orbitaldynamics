defmodule Orbital.Activity.Timeline.Normalize.PreconditionContext do
  @moduledoc false

  alias Orbital.Activity.Timeline.Normalize.FieldValuePolicy

  @inputs Map.from_keys(
            ~w(spacecraft_available payload_available antenna_available degraded
      resource_blocking_dimension incompatible_activity_types suppressed_activity_types
      command_authorized command_authorized? authority_granted command_authority_status
      authority_status required_authority required_escalation_authority command_safety_checked
      command_safety_checked? safety_checked command_safety_status safety_status activity_template
      activity_context) ++
              Enum.flat_map(FieldValuePolicy.unit_interval_field_aliases(), &elem(&1, 1)),
            true
          )

  def build(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs) do
      summarize(activity)
    else
      %{
        "precondition_status" => "clear",
        "blocked_precondition_count" => 0,
        "review_precondition_count" => 0,
        "blocked_precondition_types" => [],
        "review_precondition_types" => [],
        "preconditions" => []
      }
    end
  end

  defp summarize(activity) do
    preconditions =
      activity
      |> activity_precondition_rows()
      |> Enum.sort_by(&{&1["status"], &1["type"], &1["field"]})

    blocked = Enum.filter(preconditions, &(&1["status"] == "blocked"))
    review = Enum.filter(preconditions, &(&1["status"] == "review_required"))

    %{
      "precondition_status" => precondition_status(blocked, review),
      "blocked_precondition_count" => length(blocked),
      "review_precondition_count" => length(review),
      "blocked_precondition_types" => precondition_types(blocked),
      "review_precondition_types" => precondition_types(review),
      "preconditions" => preconditions
    }
  end

  defp activity_precondition_rows(activity) do
    []
    |> maybe_add_activity_precondition(
      first_boolean(activity, ["spacecraft_available"]) == false,
      "spacecraft_unavailable",
      "blocked",
      "spacecraft_available",
      "spacecraft availability is explicitly false"
    )
    |> maybe_add_activity_precondition(
      first_boolean(activity, ["payload_available"]) == false,
      "payload_unavailable",
      "blocked",
      "payload_available",
      "payload availability is explicitly false"
    )
    |> maybe_add_activity_precondition(
      first_boolean(activity, ["antenna_available"]) == false,
      "antenna_unavailable",
      "blocked",
      "antenna_available",
      "antenna availability is explicitly false"
    )
    |> maybe_add_activity_precondition(
      first_boolean(activity, ["degraded"]) == true,
      "degraded_mode",
      "review_required",
      "degraded",
      "activity is explicitly marked degraded"
    )
    |> maybe_add_activity_precondition(
      not is_nil(first_value(activity, ["resource_blocking_dimension"])),
      "resource_block_declared",
      "blocked",
      "resource_blocking_dimension",
      "resource blocking dimension is explicitly declared",
      encode_value(first_value(activity, ["resource_blocking_dimension"]))
    )
    |> maybe_add_depleted_margin_preconditions(activity)
    |> maybe_add_activity_type_membership_precondition(
      activity,
      first_value(activity, ["incompatible_activity_types"]),
      "activity_type_incompatible",
      "incompatible_activity_types",
      "activity type appears in incompatible activity types"
    )
    |> maybe_add_activity_type_membership_precondition(
      activity,
      first_value(activity, ["suppressed_activity_types"]),
      "activity_type_suppressed",
      "suppressed_activity_types",
      "activity type appears in suppressed activity types"
    )
    |> maybe_add_command_authority_precondition(activity)
    |> maybe_add_command_safety_preconditions(activity)
    |> add_activity_template_required_state_preconditions(activity)
  end

  defp maybe_add_command_authority_precondition(preconditions, activity) do
    case command_authority_precondition_evidence(activity) do
      nil ->
        preconditions

      {field, value, reason} ->
        maybe_add_activity_precondition(
          preconditions,
          true,
          "command_authority_missing",
          "review_required",
          field,
          reason,
          value
        )
    end
  end

  defp command_authority_precondition_evidence(activity) do
    authorized? =
      first_boolean(
        activity,
        ["command_authorized", "command_authorized?", "authority_granted"]
      )

    status =
      activity
      |> first_scalar_string(["command_authority_status", "authority_status"])
      |> normalized_token()

    required_authority =
      first_scalar_string(
        activity,
        ["required_authority", "required_escalation_authority"]
      )

    cond do
      authorized? == false ->
        {"command_authorized", false, "command authority is explicitly not granted"}

      status in [
        "missing",
        "authority_missing",
        "required",
        "operator_required",
        "review_required",
        "pending",
        "not_authorized",
        "unauthorized"
      ] ->
        {"command_authority_status",
         first_scalar_string(
           activity,
           ["command_authority_status", "authority_status"]
         ), "command authority status requires operator review"}

      not is_nil(required_authority) and authorized? != true ->
        {"required_authority", required_authority, "required command authority is declared"}

      true ->
        nil
    end
  end

  defp maybe_add_command_safety_preconditions(preconditions, activity) do
    safety_status =
      activity
      |> first_scalar_string(["command_safety_status", "safety_status"])
      |> normalized_token()

    safety_checked? =
      first_boolean(
        activity,
        [
          "command_safety_checked",
          "command_safety_checked?",
          "safety_checked"
        ]
      )

    preconditions
    |> maybe_add_activity_precondition(
      safety_status in ["failed", "fail", "unsafe", "blocked", "rejected"],
      "command_safety_failed",
      "blocked",
      "command_safety_status",
      "command safety status is explicitly unsafe or failed",
      first_scalar_string(activity, ["command_safety_status", "safety_status"])
    )
    |> maybe_add_activity_precondition(
      safety_checked? == false or
        safety_status in ["missing", "required", "unchecked", "not_checked", "pending"],
      "command_safety_unchecked",
      "review_required",
      if(safety_checked? == false, do: "command_safety_checked", else: "command_safety_status"),
      "command safety check requires review before command handoff",
      if(safety_checked? == false,
        do: false,
        else: first_scalar_string(activity, ["command_safety_status", "safety_status"])
      )
    )
  end

  defp add_activity_template_required_state_preconditions(preconditions, activity) do
    activity
    |> activity_template_required_states()
    |> Enum.reduce(preconditions, fn {index, %{"subsystem" => subsystem, "state" => state} = hint},
                                     rows ->
      maybe_add_activity_precondition(
        rows,
        true,
        "subsystem_state_required",
        "review_required",
        "activity_template.subsystem_state_hints.required_states[#{index}]",
        Map.get(hint, "reason") || "activity template declares required subsystem state",
        %{
          "subsystem" => subsystem,
          "state" => state,
          "blocking" => Map.get(hint, "blocking")
        }
        |> compact_map()
      )
    end)
  end

  defp activity_template_required_states(activity) do
    activity
    |> activity_template_required_state_sources()
    |> Enum.find_value([], fn template ->
      template
      |> get_in(["subsystem_state_hints", "required_states"])
      |> valid_required_state_hints()
      |> case do
        [] -> nil
        hints -> hints
      end
    end)
  end

  defp activity_template_required_state_sources(activity) do
    [
      activity_template_provenance(activity),
      activity_template_provenance(%{
        "activity_template" => get_in(activity, ["activity_context", "activity_template"])
      })
    ]
    |> Enum.filter(&is_map/1)
    |> Enum.map(&stringify_keys(&1))
  end

  defp valid_required_state_hints(hints) when is_list(hints) do
    hints
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{"subsystem" => subsystem, "state" => state} = hint, index}
      when is_binary(subsystem) and is_binary(state) ->
        [{index, hint}]

      _hint ->
        []
    end)
  end

  defp valid_required_state_hints(_hints), do: []

  defp maybe_add_depleted_margin_preconditions(preconditions, activity) do
    Enum.reduce(
      Orbital.Activity.Timeline.Normalize.FieldValuePolicy.unit_interval_field_aliases(),
      preconditions,
      fn {field, aliases}, rows ->
        maybe_add_activity_precondition(
          rows,
          first_number(activity, aliases) == 0.0,
          "#{field}_depleted",
          "blocked",
          field,
          "unit-interval resource margin is depleted",
          0.0
        )
      end
    )
  end

  defp maybe_add_activity_type_membership_precondition(
         preconditions,
         activity,
         activity_types,
         type,
         field,
         reason
       ) do
    activity_type = Map.get(activity, "type")
    activity_types = normalize_id_list(activity_types, []) || []

    maybe_add_activity_precondition(
      preconditions,
      activity_type in activity_types,
      type,
      "blocked",
      field,
      reason,
      activity_type
    )
  end

  defp maybe_add_activity_precondition(
         preconditions,
         false,
         _type,
         _status,
         _field,
         _reason
       ),
       do: preconditions

  defp maybe_add_activity_precondition(
         preconditions,
         true,
         type,
         status,
         field,
         reason
       ) do
    maybe_add_activity_precondition(
      preconditions,
      true,
      type,
      status,
      field,
      reason,
      nil
    )
  end

  defp maybe_add_activity_precondition(
         preconditions,
         false,
         _type,
         _status,
         _field,
         _reason,
         _value
       ),
       do: preconditions

  defp maybe_add_activity_precondition(
         preconditions,
         true,
         type,
         status,
         field,
         reason,
         value
       ) do
    row =
      %{
        "type" => type,
        "status" => status,
        "field" => field,
        "reason" => reason,
        "value" => value
      }
      |> compact_map()

    [row | preconditions]
  end

  defp precondition_status([_blocked | _rest], _review), do: "blocked"
  defp precondition_status([], [_review | _rest]), do: "review_required"
  defp precondition_status([], []), do: "clear"

  defp precondition_types(preconditions) do
    preconditions
    |> Enum.map(& &1["type"])
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp first_boolean(value, fields),
    do: Orbital.Activity.Timeline.Normalize.BooleanPolicy.first_boolean(value, fields)

  defp first_value(value, fields),
    do: Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_value(value, fields)

  defp encode_value(value),
    do: Orbital.Artifact.Encoding.encode_scalar(value)

  defp first_number(value, fields),
    do: Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number(value, fields)

  defp first_scalar_string(value, fields),
    do: Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(value, fields)

  defp normalized_token(value),
    do: Orbital.Activity.Timeline.CandidateRejectionVocabulary.normalized_token(value)

  defp activity_template_provenance(value),
    do:
      Orbital.Activity.Timeline.Normalize.TemplateProvenancePolicy.activity_template_provenance(
        value
      )

  defp stringify_keys(value),
    do: Orbital.Artifact.Encoding.stringify_keys(value)

  defp normalize_id_list(value, map_keys),
    do: Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.normalize_stable(value, map_keys)

  defp compact_map(value),
    do: Orbital.Artifact.Encoding.compact_map(value)
end
