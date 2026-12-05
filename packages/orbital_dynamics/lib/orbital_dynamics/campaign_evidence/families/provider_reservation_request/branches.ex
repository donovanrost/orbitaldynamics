defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderReservationRequest.Branches do
  @moduledoc """
  The branches stage of the provider reservation request family: a derived branch for a
  contact allocation row whose provider reservation request or review needs an operator.

  Declared like the other branches stages (`Orbital.Lineage.Branch`, `Orbital.Lineage.Rows`);
  the branch metadata reads the event. `ContactAllocation.Fanout` calls `build/2`.
  """

  alias Orbital.Lineage.{Branch, Rows}
  alias OrbitalDynamics.CampaignEvidence.Families.BranchRows
  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  @request_match_statuses ["overlap", "conflict", "unmatched", "owner_mismatch"]

  @event_fields ~w(
    source_window_id starts_at_s ends_at_s station_calendar_entry_id station_calendar_provider_id
    station_calendar_provider_entry_id station_reservation_id station_calendar_reservation_ids
    station_calendar_reserved_by station_calendar_reservation_statuses
    station_reservation_expires_at_s station_reservation_expiration_status
    station_reservation_match_status
  )

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      id:
        {"derived_contact_allocation_pressure_provider_reservation_",
         [
           {:fun, &Map.get(&1, "provider_reservation_request_status", "review_required")},
           "contact_id"
         ]},
      label: {"Derived provider reservation request pressure ", "contact_id"},
      metadata_from: :event,
      metadata:
        Enum.map(
          ["contact_id", "provider_reservation_request_status", "provider_reservation_row_scope"] ++
            @event_fields,
          &{&1, &1}
        )
    }
  end

  @doc "The branches (none or one) of a contact allocation row found at `source_path`."
  def build(row, source_path) do
    if row["contact_id"] in [nil, ""] do
      []
    else
      Branch.build(branch_declaration(), row, pressure_event(row, source_path), source_path)
    end
  end

  defp pressure_event(row, source_path) do
    scope = row["_provider_reservation_row_scope"]

    request_status =
      ScalarValues.normalized_status_token(row["_provider_reservation_request_status"])

    match_status = ScalarValues.normalized_status_token(row["station_reservation_match_status"])

    if scope in ["request", "review"] and pressure?(scope, match_status) do
      env = %{
        source_path: source_path,
        request_status: request_status,
        match_status: match_status
      }

      Rows.build(event_spec(), row, env)
    end
  end

  defp pressure?("review", _match_status), do: true
  defp pressure?("request", match_status), do: match_status in @request_match_statuses

  defp event_spec do
    status = fn field -> {:map, &ScalarValues.normalized_status_token/1, field} end

    %{
      computed: [
        {"type", {:const, "provider_reservation_request_pressure"}},
        {"source_activity_id", "contact_id"},
        {"source_activity_ids", {:map, &List.wrap/1, "contact_id"}},
        {"ground_station_id", {:first, ["ground_station_id", "station_id"]}},
        {"station_reservation_status", status.("station_reservation_status")},
        {"station_reservation_expiration_status",
         status.("station_reservation_expiration_status")},
        {"station_reservation_match_status", {:env, :match_status}},
        {"provider_reservation_request_status", {:env, :request_status}},
        {"provider_reservation_row_scope", "_provider_reservation_row_scope"},
        {"required_operator_action",
         {:first, ["required_operator_action", {:const, "review_provider_reservation_request"}]}},
        {"derivation_reasons", {:env_fun, &pressure_reasons/2}},
        {"feedback_source", {:env, :source_path}},
        {"feedback_scope", {:const, "contact_allocation_provider_reservation_request"}},
        {"trust_boundary",
         BranchRows.trust_boundary([
           ["resource_trust_boundary"],
           ["source_resource_suppression", "resource_trust_boundary"],
           ["source_resource_suppression", "resource_provenance", "trust_boundary"]
         ])},
        {"assumptions",
         {:const,
          %{
            "provider_reservation_execution" => "not_performed_by_strategy_branch",
            "schedule_mutation" => "not_performed_by_strategy_branch",
            "operator_authority" => "not_granted_by_strategy_branch"
          }}}
      ],
      passthrough:
        ~w(contact_id source_window_id starts_at_s ends_at_s direction station_calendar_entry_id
           station_calendar_provider_id station_calendar_provider_entry_id station_reservation_id
           station_calendar_reservation_ids station_calendar_reserved_by
           station_calendar_reservation_statuses station_reserved_by
           station_reservation_expires_at_s)
    }
  end

  defp pressure_reasons(row, env) do
    [
      "provider_reservation_#{row["_provider_reservation_row_scope"]}",
      env.request_status && "provider_reservation_#{env.request_status}",
      env.match_status && "provider_reservation_match_#{env.match_status}"
    ]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end
end
