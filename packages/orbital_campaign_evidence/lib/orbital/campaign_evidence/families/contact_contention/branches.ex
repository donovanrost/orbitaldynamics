defmodule Orbital.CampaignEvidence.Families.ContactContention.Branches do
  @moduledoc """
  The branches stage of the contact contention families: a derived branch for every contact a
  contention conflict group puts at risk, and for every contact a contention resolution deferred.

  Branch shapes, their shared disambiguation and the event fields are declared
  (`Orbital.Lineage.Branch`, `Orbital.Lineage.Rows`); that the decision of a recommendation is
  correlated with its candidate contacts, and which contacts a conflict group names, stays here.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.{Branch, Rows}
  alias Orbital.CampaignEvidence.Families.BranchRows
  alias Orbital.CampaignEvidence.Families.ContactAllocation

  alias Orbital.CampaignEvidence.{ActivityTiming, DownlinkActivityNormalization, ScalarValues}

  @contention_contract "contact_contention_report.v2"
  @resolution_contract "contact_contention_resolution_report.v2"
  @prefix "derived_contact_contention_pressure_"

  @group_fields ~w(
    source_window_ids required_operator_action approval_status policy_classification
    operator_action_reason station_calendar_entry_ids station_calendar_provider_ids
    station_calendar_provider_entry_ids station_calendar_overlap_entry_ids
    station_calendar_directions station_calendar_reservation_ids station_calendar_reserved_by
    station_calendar_reservation_statuses station_calendar_trust_boundary_statuses
  )

  @recommendation_fields ~w(
    selected_contact_id selected_priority selected_priority_source selection_reason
    resolution_selection_rule resolution_priority_override_count
    resolution_priority_override_contact_ids capacity_pack_group_id capacity_pack_status
    capacity_pack_capacity_fraction capacity_pack_used_fraction capacity_pack_unused_fraction
    capacity_pack_contact_ids_by_direction capacity_pack_selected_contact_ids_by_direction
    capacity_pack_deferred_contact_ids_by_direction
    capacity_pack_required_capacity_fraction_by_direction
    capacity_pack_selected_required_capacity_fraction_by_direction
    capacity_pack_deferred_required_capacity_fraction_by_direction review_status approval_status
    policy_classification required_operator_action
  )

  @doc "The branch declaration of conflicts and resolutions (see `Orbital.Lineage.Branch`)."
  def branch_declaration(:conflict) do
    %{
      id: {@prefix <> "conflict_", [{:fun, &(&1["id"] || "conflict")}, "_contact_id"]},
      label: {"Derived contact contention conflict ", "_contact_id"},
      metadata: [
        {"contention_group_id", "id"},
        {"resource_scope", "resource_scope"},
        {"operator_action_reason", "operator_action_reason"}
      ],
      disambiguation: disambiguation()
    }
  end

  def branch_declaration(:resolution) do
    %{
      id: {@prefix <> "deferred_", ["_contact_id"]},
      label: {"Derived contact contention pressure ", "_contact_id"},
      metadata: [
        {"contention_group_id", "group_id"},
        {"selected_contact_id", "selected_contact_id"},
        {"selection_reason", "selection_reason"},
        {"resolution_selection_rule", "resolution_selection_rule"},
        {"selected_priority_source", "selected_priority_source"}
      ],
      disambiguation: disambiguation()
    }
  end

  defp disambiguation do
    %{
      only_prefix: @prefix,
      base_key: "contact_contention_branch_base_id",
      identity_key: "contact_contention_branch_identity",
      identity:
        {:join,
         ~w(source_window_id source_window_ids feedback_source contention_group_id selected_contact_id source_activity_id source_activity_ids ground_station_id required_downlink_mb starts_at_s ends_at_s)},
      duplicate_pass: true
    }
  end

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration(:conflict))

  ## From reports

  @doc "The conflict branches of the contention reports (`[{path, report}]`)."
  def conflicts_from_reports(entries),
    do:
      from_reports(
        entries,
        @contention_contract,
        "conflict_groups",
        &conflict(&1, &2 <> ".conflict_groups")
      )

  @doc "The deferral branches of the contention resolution reports (`[{path, report}]`)."
  def resolutions_from_reports(entries),
    do: from_reports(entries, @resolution_contract, "recommendations", &resolution/2)

  defp from_reports(entries, contract, key, build) do
    Enum.flat_map(entries, fn {source_path, report} ->
      if report["schema_contract"] == contract do
        mark = %{"_source_report_trust_boundary" => BranchRows.report_trust_boundary(report)}

        report
        |> Map.get(key, [])
        |> List.wrap()
        |> Enum.map(&Map.merge(Encoding.encode_value(&1), mark))
        |> Enum.flat_map(&build.(&1, source_path))
      else
        []
      end
    end)
  end

  ## Resolutions

  @doc "The branches of the contacts a resolution recommendation deferred."
  def resolution(recommendation, source_path) do
    if identity_correlated?(recommendation) do
      recommendation
      |> Map.get("deferred_contact_ids", [])
      |> List.wrap()
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.flat_map(fn contact_id ->
        source_contact = candidate(recommendation, contact_id)

        if ScalarValues.stable_id_string?(contact_id) and
             deferred_downlink?(recommendation, source_contact) do
          env = %{
            source_path: source_path,
            bound: %{
              contact: source_contact,
              requirement: requirement(recommendation, contact_id)
            }
          }

          event = Rows.build(resolution_spec(contact_id), recommendation, env)
          row = Map.put(recommendation, "_contact_id", contact_id)
          Branch.build(branch_declaration(:resolution), row, event, source_path)
        else
          []
        end
      end)
    else
      []
    end
  end

  defp resolution_spec(contact_id) do
    contact = fn key -> {:from, :contact, key} end

    %{
      computed:
        [
          {"scenario_id", {:first, [contact.("scenario_id"), "selected_scenario_id"]}},
          {"spacecraft_id", {:first, [contact.("spacecraft_id"), contact.("scenario_id")]}},
          {"contact_id", {:const, contact_id}},
          {"source_activity_id", {:const, contact_id}},
          {"source_activity_ids", {:const, [contact_id]}},
          {"contention_group_id", "group_id"},
          {"required_capacity_fraction", {:from, :requirement, "required_capacity_fraction"}},
          {"required_capacity_fraction_source",
           {:from, :requirement, "required_capacity_fraction_source"}},
          {"derivation_reasons", {:fun, &resolution_reasons/1}},
          {"feedback_scope", {:const, "contact_contention_resolution"}},
          {"trust_boundary", trust_boundary()}
        ] ++ downlink_computed("starts_at_s", "ends_at_s"),
      passthrough: @recommendation_fields
    }
  end

  defp resolution_reasons(recommendation) do
    reasons(
      "contact_contention_deferred",
      [
        recommendation["selection_reason"],
        recommendation["resolution_selection_rule"],
        recommendation["capacity_pack_status"]
      ]
    )
  end

  ## Conflicts

  @doc "The branches of the contacts of a conflict group."
  def conflict(group, source_path) do
    group
    |> conflict_contacts()
    |> Enum.flat_map(fn source_contact ->
      contact_id =
        Orbital.CampaignEvidence.Families.ContactAllocation.Branches.contact_identity(
          source_contact
        )

      if ScalarValues.stable_id_string?(contact_id) and deferred_downlink?(group, source_contact) do
        env = %{source_path: source_path, bound: %{contact: source_contact}}
        event = Rows.build(conflict_spec(contact_id), group, env)
        row = Map.put(group, "_contact_id", contact_id)
        Branch.build(branch_declaration(:conflict), row, event, source_path)
      else
        []
      end
    end)
  end

  defp conflict_spec(contact_id) do
    contact = fn key -> {:from, :contact, key} end

    %{
      computed:
        [
          {"scenario_id",
           {:first, [contact.("scenario_id"), {:fun, &first_stable(&1["scenario_ids"])}]}},
          {"spacecraft_id",
           {:first,
            [
              contact.("spacecraft_id"),
              contact.("scenario_id"),
              "spacecraft_id",
              {:fun, &first_stable(&1["spacecraft_ids"])}
            ]}},
          {"contact_id", {:const, contact_id}},
          {"source_activity_id", {:const, contact_id}},
          {"source_activity_ids", {:const, [contact_id]}},
          {"contention_group_id", "id"},
          {"contention_resource_scope", "resource_scope"},
          {"contention_contact_count", "contact_count"},
          {"contention_contact_ids", "contact_ids"},
          {"contention_duplicate_contact_ids", "duplicate_contact_ids"},
          {"contention_duplicate_contact_id_count", "duplicate_contact_id_count"},
          {"review_status", {:first, ["review_status", "approval_status"]}},
          {"derivation_reasons", {:fun, &conflict_reasons/1}},
          {"feedback_scope", {:const, "contact_contention"}},
          {"trust_boundary", trust_boundary()},
          {"source_contact_candidate", {:bound, :contact}}
        ] ++ downlink_computed("starts_at_s", "ends_at_s"),
      passthrough: @group_fields
    }
  end

  defp conflict_reasons(group),
    do:
      reasons("contact_contention_conflict", [
        group["operator_action_reason"],
        group["resource_scope"],
        group["approval_status"]
      ])

  defp conflict_contacts(group) do
    case Map.fetch(group, "source_contact_candidates") do
      :error ->
        fallback_conflict_contacts(group)

      {:ok, candidates} when is_list(candidates) ->
        contacts = candidates |> Enum.filter(&is_map/1) |> Enum.map(&Encoding.encode_value/1)
        if conflict_candidate_ids_correlated?(group, contacts), do: contacts, else: []

      {:ok, _candidates} ->
        []
    end
  end

  defp fallback_conflict_contacts(group) do
    group
    |> Map.get("contact_ids", [])
    |> List.wrap()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.filter(&ScalarValues.stable_id_string?/1)
    |> Enum.map(fn contact_id ->
      Encoding.compact_map(%{
        "id" => contact_id,
        "contact_id" => contact_id,
        "type" => group_activity_type(group),
        "direction" => group["direction"],
        "scenario_id" => first_stable(group["scenario_ids"]),
        "spacecraft_id" => group["spacecraft_id"] || first_stable(group["spacecraft_ids"]),
        "ground_station_id" => group["ground_station_id"],
        "starts_at_s" => group["starts_at_s"],
        "ends_at_s" => group["ends_at_s"]
      })
    end)
  end

  defp conflict_candidate_ids_correlated?(group, contacts) do
    contact_ids =
      group |> Map.get("contact_ids", []) |> List.wrap() |> Enum.map(&Encoding.encode_value/1)

    candidate_ids =
      Enum.map(
        contacts,
        &(&1
          |> Orbital.CampaignEvidence.Families.ContactAllocation.Branches.contact_identity()
          |> Encoding.encode_value())
      )

    Enum.all?(contact_ids ++ candidate_ids, &ScalarValues.stable_id_string?/1) and
      Enum.sort(contact_ids) == Enum.sort(candidate_ids)
  end

  defp group_activity_type(group) do
    if group["direction"] == "downlink" or "downlink" in List.wrap(group["directions"]),
      do: "downlink",
      else: "planned_contact"
  end

  ## Shared facts

  defp downlink_computed(start_key, end_key) do
    contact = fn key -> {:from, :contact, key} end

    [
      {"type", {:const, "downlink_completion_gap"}},
      {"ground_station_id", {:env_fun, &ground_station_id/2}},
      {"required_contacts", {:const, 1}},
      {"planned_contacts", {:const, 0}},
      {"required_downlink_mb", {:env_fun, &required_downlink_mb/2}},
      {"planned_downlink_mb", {:const, 0.0}},
      {start_key, {:first, [{:env_fun, &activity_start/2}, start_key]}},
      {end_key, {:first, [{:env_fun, &activity_end/2}, end_key]}},
      {"source_window_id",
       {:first_where, &ScalarValues.stable_id_string?/1,
        [
          contact.("source_window_id"),
          {:from_path, :contact, ["source_window", "id"]},
          {:from_path, :contact, ["activity_context", "source_window_id"]}
        ]}},
      {"downlink_completion_sources", {:env_fun, &completion_sources/2}},
      {"downlink_demand_sources", {:env_fun, &demand_sources/2}},
      {"feedback_source", {:env, :source_path}}
    ]
  end

  defp activity_start(_row, env), do: ActivityTiming.activity_raw_start(env.bound.contact)
  defp activity_end(_row, env), do: ActivityTiming.activity_raw_end(env.bound.contact)

  defp ground_station_id(row, %{bound: %{contact: contact}}) do
    Enum.find(
      [
        contact["ground_station_id"],
        contact["station_id"],
        DownlinkActivityNormalization.nested_ground_station_id(contact),
        row["ground_station_id"]
      ],
      &ScalarValues.stable_id_string?/1
    )
  end

  defp required_downlink_mb(_row, %{bound: %{contact: contact}}) do
    [
      contact["required_downlink_mb"],
      contact["estimated_throughput_mb"],
      contact["planned_throughput_mb"],
      get_in(contact, ["throughput_model", "required_downlink_mb"]),
      get_in(contact, ["throughput_model", "estimated_throughput_mb"]),
      get_in(contact, ["throughput_model", "planned_throughput_mb"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&ScalarValues.positive_number?/1)
  end

  defp demand_sources(_row, %{bound: %{contact: contact}}) do
    case BranchRows.nested_sources(contact, "downlink_demand") do
      [] -> BranchRows.nested_sources(contact, "downlink_completion") |> presence()
      sources -> sources
    end
  end

  defp completion_sources(_row, %{bound: %{contact: contact}}),
    do: contact |> BranchRows.nested_sources("downlink_completion") |> presence()

  defp presence([]), do: nil
  defp presence(sources), do: sources

  defp deferred_downlink?(row, contact) do
    DownlinkActivityNormalization.downlink?(contact) or row["direction"] == "downlink" or
      "downlink" in List.wrap(row["directions"])
  end

  defp first_stable(values),
    do: values |> List.wrap() |> Enum.find(&ScalarValues.stable_id_string?/1)

  defp reasons(first, rest), do: Enum.uniq(Enum.reject([first | rest], &(&1 in [nil, ""])))

  defp trust_boundary do
    {:first,
     [
       "trust_boundary",
       {:path, ["provenance", "trust_boundary"]},
       {:from, :contact, "trust_boundary"},
       {:from_path, :contact, ["provenance", "trust_boundary"]},
       "_source_report_trust_boundary"
     ]}
  end

  ## Resolution candidates

  defp candidates(recommendation) do
    recommendation
    |> Map.get("source_contact_candidates", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Encoding.encode_value/1)
  end

  defp candidate(recommendation, contact_id),
    do:
      Enum.find(
        candidates(recommendation),
        %{},
        &(Orbital.CampaignEvidence.Families.ContactAllocation.Branches.contact_identity(&1) ==
            contact_id)
      )

  defp requirement(recommendation, contact_id) do
    recommendation
    |> Map.get("capacity_requirement_rows", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.find(
      %{},
      &(Orbital.CampaignEvidence.Families.ContactAllocation.Branches.contact_identity(&1) ==
          contact_id)
    )
  end

  defp identity_correlated?(recommendation) do
    decision_ids =
      Enum.map(
        [
          recommendation["selected_contact_id"]
          | List.wrap(recommendation["deferred_contact_ids"])
        ],
        &Encoding.encode_value/1
      )

    candidate_ids =
      recommendation
      |> candidates()
      |> Enum.map(
        &(&1
          |> Orbital.CampaignEvidence.Families.ContactAllocation.Branches.contact_identity()
          |> Encoding.encode_value())
      )

    decision_ids != [] and Enum.all?(decision_ids, &ScalarValues.stable_id_string?/1) and
      length(Enum.uniq(decision_ids)) == length(decision_ids) and
      Enum.sort(decision_ids) == Enum.sort(candidate_ids)
  end
end
