defmodule Orbital.ReplanningEvidence.Families.ContactAllocation.Branches do
  @moduledoc """
  The branches stage of the contact allocation family: a derived branch for every allocation row
  of a downlink contact that was deferred or blocked.

  The branch shape and its disambiguation are declared (`Orbital.Lineage.Branch`), the event
  fields are a row spec (`Orbital.Lineage.Rows`) over the row and its source contact; the
  rules for finding the source contact, station, window and demand stay here. Provider
  reservation, suppression and summary branches fan out from the same rows
  (`Orbital.ReplanningEvidence.Families.ContactAllocation.Fanout`).
  """

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.{Branch, Rows}

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    ReplanningEvidence.ContactAllocationSummaryPressureRows,
    CampaignEvidence.DownlinkActivityNormalization,
    CampaignEvidence.ScalarValues
  }

  alias Orbital.ReplanningEvidence.Families.ContactAllocation.Fanout,
    as: ContactAllocationFanout

  @pressure_statuses ["deferred", "blocked", "policy_blocked"]
  @pressure_prefix "derived_contact_allocation_pressure_"

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      fragment: &Branch.fragment/1,
      id: {@pressure_prefix, [{:fun, &effective_status/1}, "contact_id"]},
      label: {"Derived contact allocation pressure ", "contact_id"},
      metadata: [
        {"contact_allocation_status", "allocation_status"},
        {"contact_effective_allocation_status", "effective_allocation_status"},
        {"contact_allocation_reason", "allocation_reason"},
        {"contact_review_status", "review_status"},
        {"contact_approval_status", "approval_status"},
        {"capacity_pack_group_id", "capacity_pack_group_id"},
        {"capacity_pack_status", "capacity_pack_status"},
        {"capacity_pack_capacity_fraction", "capacity_pack_capacity_fraction"},
        {"capacity_pack_used_fraction", "capacity_pack_used_fraction"},
        {"contact_policy_classification", {:path, ["policy_decision", "classification"]}}
      ],
      disambiguation: %{
        only_prefix: @pressure_prefix,
        base_key: "contact_allocation_branch_base_id",
        identity_key: "contact_allocation_branch_identity",
        identity:
          {:join,
           ~w(source_window_id source_window_ids source_activity_id source_activity_ids downlink_completion_source downlink_completion_sources downlink_demand_source downlink_demand_sources ground_station_id station_reservation_id station_reserved_by station_reservation_status station_reservation_match_status station_calendar_entry_id station_calendar_entry_status feedback_source required_downlink_mb starts_at_s ends_at_s)},
        duplicate_pass: true
      }
    }
  end

  ## From reports and summaries

  @doc "The branches of the collected reports (`[{path, report}]`)."
  def from_reports(entries) do
    Enum.flat_map(entries, fn {path, report} ->
      trust_boundary = report_trust_boundary(report)

      report
      |> Map.get("rows", [])
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.flat_map(fn row ->
        row
        |> Map.put("_source_report_trust_boundary", trust_boundary)
        |> ContactAllocationFanout.branches(path)
      end)
    end)
  end

  @doc "The branches of the collected summaries (`[{path, summary}]`)."
  def from_summaries(entries) do
    Enum.flat_map(entries, fn {path, summary} ->
      trust_boundary = report_trust_boundary(summary)

      summary
      |> ContactAllocationSummaryPressureRows.rows()
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.map(&Map.put(&1, "_source_report_trust_boundary", trust_boundary))
      |> Enum.flat_map(&ContactAllocationFanout.branches(&1, path))
    end)
  end

  defp report_trust_boundary(report),
    do: Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

  @doc "The branches (none or one) of an allocation row found at `source_path`."
  def build(row, source_path) do
    if row["contact_id"] in [nil, ""] do
      []
    else
      Branch.build(branch_declaration(), row, pressure_event(row, source_path), source_path)
    end
  end

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration())

  @doc "The identity a contact map carries."
  def contact_identity(contact) do
    Map.get(contact, "id") || Map.get(contact, "contact_id") ||
      Map.get(contact, "activity_id") || Map.get(contact, "source_activity_id") ||
      Map.get(contact, "downlink_activity_id")
  end

  ## The event

  defp effective_status(row),
    do: Map.get(row, "effective_allocation_status") || Map.get(row, "allocation_status")

  defp pressure_event(row, source_path) do
    status = effective_status(row)

    if status in @pressure_statuses and downlink_allocation_row?(row) do
      env = %{
        source_path: source_path,
        status: status,
        bound: %{contact: source_contact(row)}
      }

      Rows.build(event_spec(), row, env)
    end
  end

  defp event_spec do
    contact_or = fn key -> {:first, [key, {:from, :contact, key}]} end

    demand = fn kind ->
      {:env_fun, fn row, env -> downlink_sources(row, env.bound.contact, kind) end}
    end

    %{
      computed:
        [
          {"type", {:const, "downlink_completion_gap"}},
          {"scenario_id", {:first, ["scenario_id", "spacecraft_id"]}},
          {"spacecraft_id", {:first, ["spacecraft_id", "scenario_id"]}},
          {"ground_station_id", {:env_fun, &ground_station_id(&1, &2.bound.contact)}},
          {"required_contacts", {:const, 1}},
          {"planned_contacts", {:const, 0}},
          {"required_downlink_mb", {:env_fun, &required_downlink_mb(&1, &2.bound.contact)}},
          {"planned_downlink_mb", {:const, 0.0}},
          {"starts_at_s",
           {:env_fun,
            &(ActivityTiming.activity_raw_start(&1) ||
                ActivityTiming.activity_raw_start(&2.bound.contact))}},
          {"ends_at_s",
           {:env_fun,
            &(ActivityTiming.activity_raw_end(&1) ||
                ActivityTiming.activity_raw_end(&2.bound.contact))}},
          {"source_activity_id", "contact_id"},
          {"source_activity_ids", {:map, &List.wrap/1, "contact_id"}},
          {"source_window_id", {:env_fun, &source_window_id(&1, &2.bound.contact)}},
          {"realized_status", {:env, :status}},
          {"contact_result", "allocation_reason"},
          {"capacity_pack_contact_ids_by_direction", "contact_ids_by_direction"},
          {"capacity_pack_selected_contact_ids_by_direction",
           "selected_contact_ids_by_direction"},
          {"capacity_pack_deferred_contact_ids_by_direction",
           "deferred_contact_ids_by_direction"},
          {"capacity_pack_required_capacity_fraction_by_direction",
           "required_capacity_fraction_by_direction"},
          {"capacity_pack_selected_required_capacity_fraction_by_direction",
           "selected_required_capacity_fraction_by_direction"},
          {"capacity_pack_deferred_required_capacity_fraction_by_direction",
           "deferred_required_capacity_fraction_by_direction"},
          {"policy_classification", {:path, ["policy_decision", "classification"]}},
          {"policy_bundle_id", {:path, ["policy_decision", "policy_bundle_id"]}},
          {"downlink_completion_source",
           {:first,
            [
              "downlink_completion_source",
              {:from, :contact, "downlink_completion_source"},
              {:from_path, :contact, ["throughput_model", "downlink_completion_source"]},
              {:from_path, :contact, ["activity_context", "downlink_completion_source"]}
            ]}},
          {"downlink_demand_sources", demand.(:demand)},
          {"downlink_completion_sources", demand.(:completion)},
          {"derivation_reasons", {:env_fun, &pressure_reasons(&1, &2.status)}},
          {"feedback_source", {:env, :source_path}},
          {"feedback_scope", {:const, "contact_allocation"}},
          {"trust_boundary", {:fun, &trust_boundary/1}}
        ] ++
          Enum.map(
            ~w(station_reservation_id station_reserved_by station_reservation_status station_reservation_match_status station_calendar_entry_id station_calendar_entry_status station_calendar_directions),
            &{&1, contact_or.(&1)}
          ),
      passthrough: ~w(
        contact_id allocation_status effective_allocation_status allocation_reason
        capacity_pack_group_id capacity_pack_status capacity_pack_capacity_fraction
        capacity_pack_used_fraction capacity_pack_unused_fraction required_capacity_fraction
        required_capacity_fraction_source review_status approval_status policy_decision
      ),
      compact: &Encoding.compact_map/1
    }
  end

  defp pressure_reasons(row, status) do
    [
      "contact_allocation_#{status}",
      row["allocation_reason"],
      row["capacity_pack_status"],
      row["suppressed_reason"],
      row["station_reservation_match_status"],
      row["station_calendar_entry_status"]
    ]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  defp trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      Map.get(row, "resource_trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_resource_suppression", "resource_trust_boundary"]) ||
      get_in(row, ["source_resource_suppression", "resource_provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  ## The source contact

  defp downlink_allocation_row?(row),
    do:
      DownlinkActivityNormalization.downlink?(row) or
        DownlinkActivityNormalization.downlink?(source_contact(row))

  defp source_contact(row) do
    contact_id = row["contact_id"]

    cond do
      is_map(row["source_contact_candidate"]) ->
        Encoding.encode_value(row["source_contact_candidate"])

      source_contact = direct_source_contact(row, contact_id) ->
        source_contact

      is_list(get_in(row, ["source_contention_recommendation", "source_contact_candidates"])) ->
        row
        |> get_in(["source_contention_recommendation", "source_contact_candidates"])
        |> Enum.map(&Encoding.encode_value/1)
        |> Enum.find(%{}, &contact_match?(&1, contact_id))

      true ->
        %{}
    end
  end

  defp direct_source_contact(row, contact_id) do
    [
      row["source_contact"],
      row["contact_candidate"],
      row["contact"],
      row["source_contacts"],
      row["contact_candidates"],
      row["contacts"]
    ]
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.find(&contact_match?(&1, contact_id))
  end

  defp contact_match?(contact, contact_id),
    do: contact_id in [nil, ""] or contact_identity(contact) == contact_id

  defp ground_station_id(row, contact) do
    Enum.find(
      [
        row["ground_station_id"],
        row["station_id"],
        DownlinkActivityNormalization.nested_ground_station_id(row),
        contact["ground_station_id"],
        contact["station_id"],
        DownlinkActivityNormalization.nested_ground_station_id(contact)
      ],
      &ScalarValues.stable_id_string?/1
    )
  end

  # The row's value, else its source contact's, top level then in `nested` maps.
  defp from_row_or_contact(row, contact, key, nested) do
    for source <- [row, contact],
        value <- [source[key] | Enum.map(nested, &get_in(source, [&1, key]))],
        do: value
  end

  defp source_window_id(row, contact) do
    [
      row["source_window_id"],
      get_in(row, ["source_window", "id"]),
      get_in(row, ["activity_context", "source_window_id"]),
      contact["source_window_id"],
      get_in(contact, ["source_window", "id"]),
      get_in(contact, ["activity_context", "source_window_id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp required_downlink_mb(row, contact) do
    keys = ["required_downlink_mb", "estimated_throughput_mb", "planned_throughput_mb"]

    [
      row,
      get_in_all(row, "throughput_model", keys),
      contact,
      get_in_all(contact, "throughput_model", keys)
    ]
    |> Enum.flat_map(fn
      %{} = map -> Enum.map(keys, &map[&1])
      values when is_list(values) -> values
    end)
    |> Enum.map(&Encoding.numeric_value/1)
    |> Enum.find(fn value -> is_number(value) and value > 0.0 end)
  end

  defp get_in_all(source, nested, keys), do: Enum.map(keys, &get_in(source, [nested, &1]))

  defp downlink_sources(row, contact, :demand) do
    case sources(row, contact, ["downlink_demand_source", "downlink_demand_sources"]) do
      [] -> downlink_sources(row, contact, :completion)
      sources -> sources
    end
  end

  defp downlink_sources(row, contact, :completion) do
    case sources(row, contact, ["downlink_completion_source", "downlink_completion_sources"]) do
      [] -> nil
      sources -> sources
    end
  end

  defp sources(row, contact, fields) do
    fields
    |> Enum.flat_map(
      &from_row_or_contact(row, contact, &1, ["throughput_model", "activity_context"])
    )
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
