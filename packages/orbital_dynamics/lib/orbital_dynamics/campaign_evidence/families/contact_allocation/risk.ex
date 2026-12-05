defmodule OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Risk do
  @moduledoc """
  The risks of a contact allocation replay summary: station reservation conflicts and provider
  reservation requests that need review, one row per contact.
  """

  @source "candidate_source.contact_allocation_replay_summary"

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      suppressed_by: {:ref, :contact_allocation},
      gate: [],
      rows: [
        %{
          name: :reservation_conflict,
          expand: "reservation_conflict_contact_ids_by_match_status",
          bind: %{
            expiration_status: {:found_in, "station_reservation_contact_ids_by_expiration_status"}
          },
          fields: %{
            "type" => {:const, "downlink_completion_gap"},
            "severity" => {:const, "medium"},
            "reason" =>
              {:text,
               [
                 "candidate source contact allocation replay reports station reservation conflict for contact ",
                 :item
               ]},
            "contact_id" => :item,
            "source_activity_id" => :item,
            "source_activity_ids" => {:list, :item},
            "station_reservation_id" =>
              {:indexed, "reservation_conflict_reservation_ids_by_match_status"},
            "station_reservation_match_status" => :group,
            "station_reservation_expiration_status" => {:bound, :expiration_status},
            "feedback_source" => {:const, @source},
            "feedback_scope" => {:const, "contact_allocation"},
            "derivation_reasons" => {:const, ["contact_allocation_reservation_conflict"]}
          }
        },
        %{
          name: :provider_review,
          expand: "provider_reservation_review_contact_ids_by_match_status",
          bind: %{
            expiration_status: {:found_in, "station_reservation_contact_ids_by_expiration_status"}
          },
          fields: %{
            "type" => {:const, "provider_reservation_request_review"},
            "severity" => {:const, "high"},
            "reason" =>
              {:text,
               [
                 "candidate source contact allocation replay reports provider reservation review for contact ",
                 :item
               ]},
            "contact_id" => :item,
            "source_activity_id" => :item,
            "source_activity_ids" => {:list, :item},
            "station_reservation_match_status" => :group,
            "station_reservation_expiration_status" => {:bound, :expiration_status},
            "provider_reservation_request_status" => {:const, "review_required"},
            "provider_reservation_row_scope" => {:const, "review"},
            "feedback_source" => {:const, @source},
            "feedback_scope" => {:const, "contact_allocation_provider_reservation_request"}
          }
        },
        %{
          name: :provider_request,
          expand: "provider_reservation_request_contact_ids_by_match_status",
          bind: %{
            expiration_status: {:found_in, "station_reservation_contact_ids_by_expiration_status"}
          },
          skip_unless: {:expiration_status, ["expired", "missing"]},
          fields: %{
            "type" => {:const, "provider_reservation_request_review"},
            "severity" => {:const, "high"},
            "reason" =>
              {:text,
               [
                 "candidate source contact allocation replay reports ",
                 {:bound, :expiration_status},
                 " reservation evidence for request-ready provider contact ",
                 :item
               ]},
            "contact_id" => :item,
            "source_activity_id" => :item,
            "source_activity_ids" => {:list, :item},
            "station_reservation_match_status" => :group,
            "station_reservation_expiration_status" => {:bound, :expiration_status},
            "provider_reservation_request_status" => {:const, "request_ready"},
            "provider_reservation_row_scope" => {:const, "request"},
            "required_operator_action" => {:const, "review_provider_reservation_request"},
            "feedback_source" => {:const, @source},
            "feedback_scope" => {:const, "contact_allocation_provider_reservation_request"}
          }
        }
      ]
    }
  end
end
