defmodule OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Branches do
  @moduledoc """
  The branches stage of the contact filter family: a derived branch for every downlink
  candidate a contact filter suppressed.

  The branch shape and its disambiguation are declared (`Orbital.Lineage.Branch`) and so are the
  event fields (`Orbital.Lineage.Rows`); the contact suppression fanout of contact allocation
  rows builds the same branches through `build/2`.
  """

  alias Orbital.Lineage.{Branch, Rows}
  alias OrbitalDynamics.CampaignEvidence.Families.BranchRows
  alias OrbitalDynamics.CampaignPlanner.{DownlinkActivityNormalization, ScalarValues}

  @prefix "derived_contact_filter_pressure_"

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      id: {@prefix, [{:fun, &suppressed_reason/1}, {:fun, &contact_id/1}]},
      label: {"Derived contact filter pressure ", {:fun, &contact_id/1}},
      metadata: [
        {"suppressed_reason", "suppressed_reason"},
        {"suppression_review_status", "review_status"},
        {"station_reservation_match_status", "station_reservation_match_status"}
      ],
      disambiguation: %{
        only_prefix: @prefix,
        base_key: "contact_filter_branch_base_id",
        identity_key: "contact_filter_branch_identity",
        identity:
          {:join,
           ~w(source_window_id source_window_ids feedback_source source_activity_id source_activity_ids maneuver_id execution_uncertainty_status execution_uncertainty_source timing_3sigma_s delta_v_3sigma_magnitude_km_s ground_station_id required_downlink_mb starts_at_s ends_at_s)},
        duplicate_pass: true
      }
    }
  end

  @doc "The branches of the collected reports (`[{path, report}]`)."
  def from_reports(entries), do: BranchRows.suppressed_candidates(entries, &build/2)

  @doc "The branches (none or one) of a suppressed candidate row found at `source_path`."
  def build(row, source_path) do
    if ScalarValues.stable_id_string?(contact_id(row)) do
      Branch.build(branch_declaration(), row, pressure_event(row, source_path), source_path)
    else
      []
    end
  end

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration())

  defp suppressed_reason(row), do: Map.get(row, "suppressed_reason", "suppressed")
  defp contact_id(row), do: row["contact_id"] || row["id"] || row["activity_id"]

  defp pressure_event(row, source_path) do
    if DownlinkActivityNormalization.downlink?(row),
      do: Rows.build(event_spec(), row, %{source_path: source_path})
  end

  defp event_spec do
    number = fn keys -> {:map, &ScalarValues.numeric_or_nil/1, {:first, keys}} end
    contact = {:fun, &contact_id/1}

    %{
      computed: [
        {"type", {:const, "downlink_completion_gap"}},
        {"scenario_id", {:first, ["scenario_id", "spacecraft_id"]}},
        {"spacecraft_id", {:first, ["spacecraft_id", "scenario_id"]}},
        {"ground_station_id", {:fun, &ground_station_id/1}},
        {"required_contacts", {:const, 1}},
        {"planned_contacts", {:const, 0}},
        {"required_downlink_mb", {:fun, &required_downlink_mb/1}},
        {"planned_downlink_mb", {:const, 0.0}},
        {"starts_at_s", number.(["starts_at_s", "start_s"])},
        {"ends_at_s", number.(["ends_at_s", "end_s"])},
        {"contact_id", contact},
        {"source_activity_id", contact},
        {"source_activity_ids", {:map, &List.wrap/1, contact}},
        {"source_window_id", {:first, ["source_window_id", {:path, ["source_window", "id"]}]}},
        {"downlink_demand_sources", {:fun, &demand_sources/1}},
        {"downlink_completion_sources", {:fun, &completion_sources/1}},
        {"derivation_reasons", {:fun, &pressure_reasons/1}},
        {"feedback_source", {:env, :source_path}},
        {"feedback_scope", {:const, "contact_filter"}},
        {"trust_boundary",
         BranchRows.trust_boundary([
           ["resource_trust_boundary"],
           ["source_resource_suppression", "resource_trust_boundary"],
           ["source_resource_suppression", "resource_provenance", "trust_boundary"]
         ])}
      ],
      passthrough: ~w(
        suppressed_reason review_status approval_status policy_classification contact_filter_status
        suppression_status required_operator_action station_reservation_id station_reserved_by
        station_reservation_status station_reservation_match_status station_calendar_entry_status
        station_calendar_entry_id
      )
    }
  end

  defp ground_station_id(row) do
    Enum.find(
      [
        row["ground_station_id"],
        row["station_id"],
        DownlinkActivityNormalization.nested_ground_station_id(row)
      ],
      &ScalarValues.stable_id_string?/1
    )
  end

  defp required_downlink_mb(row) do
    [
      row["required_downlink_mb"],
      row["estimated_throughput_mb"],
      row["planned_throughput_mb"],
      get_in(row, ["throughput_model", "required_downlink_mb"]),
      get_in(row, ["throughput_model", "estimated_throughput_mb"]),
      get_in(row, ["throughput_model", "planned_throughput_mb"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&ScalarValues.positive_number?/1)
  end

  defp demand_sources(row) do
    case BranchRows.nested_sources(row, "downlink_demand") do
      [] -> completion_sources(row)
      sources -> sources
    end
  end

  defp completion_sources(row) do
    case BranchRows.nested_sources(row, "downlink_completion") do
      [] -> nil
      sources -> sources
    end
  end

  defp pressure_reasons(row) do
    ["contact_filter_suppressed" | pressure_fields(row)]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  defp pressure_fields(row),
    do: [
      row["suppressed_reason"],
      row["station_reservation_match_status"],
      row["station_calendar_entry_status"]
    ]
end
