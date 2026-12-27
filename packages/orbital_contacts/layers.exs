# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  {:network, [paths: ["orbital/contacts/network"]]},
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital/contacts/contact_identity",
       "orbital/contacts/contact_normalization",
       "orbital/contacts/contact_planning/command_window",
       "orbital/contacts/contact_planning/contact_allocation",
       "orbital/contacts/contact_planning/contact_contention",
       "orbital/contacts/contact_planning/contact_intent",
       "orbital/contacts/contact_planning/link_capacity",
       "orbital/contacts/contact_planning/relay_data_path",
       "orbital/contacts/ground_network/contact_filter",
       "orbital/contacts/ground_network/source_station_calendar",
       "orbital/contacts/ground_network/station_calendar",
       "orbital/contacts/provider_result",
       "orbital/contacts/spec_fragments"
     ]
   ]},
  # Hand-written contract validators that spec `Checks` modules call.
  {:contracts, [paths: ["orbital/contacts/contracts"]]},
  # Spec check modules: read the contract validators and are called by the specs.
  {:spec_checks,
   [
     paths: [
       "orbital/contacts/contact_planning/contact_allocation/checks",
       "orbital/contacts/contact_planning/contact_contention/checks",
       "orbital/contacts/contact_planning/contact_intent/summary_spec/checks",
       "orbital/contacts/contact_planning/link_capacity/checks",
       "orbital/contacts/ground_network/station_calendar/checks"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/contacts/contact_planning/contact_intent/spec",
       "orbital/contacts/contact_planning/command_window/report_spec",
       "orbital/contacts/contact_planning/contact_allocation/capacity_pack_summary_spec",
       "orbital/contacts/contact_planning/contact_allocation/provider_reservation_request_summary_spec",
       "orbital/contacts/contact_planning/contact_allocation/report_spec",
       "orbital/contacts/contact_planning/contact_allocation/reservation_conflict_summary_spec",
       "orbital/contacts/contact_planning/contact_allocation/station_pressure_summary_spec",
       "orbital/contacts/contact_planning/contact_allocation/summary_spec",
       "orbital/contacts/contact_planning/contact_contention/report_spec",
       "orbital/contacts/contact_planning/contact_contention/resolution_report_spec",
       "orbital/contacts/contact_planning/contact_contention/resolution_summary_spec",
       "orbital/contacts/contact_planning/contact_intent/summary_spec",
       "orbital/contacts/contact_planning/link_capacity/report_spec",
       "orbital/contacts/contact_planning/link_capacity/summary_spec",
       "orbital/contacts/contact_planning/relay_data_path/summary_spec",
       "orbital/contacts/ground_network/contact_filter/report_spec",
       "orbital/contacts/ground_network/station_calendar/precedence_summary_spec",
       "orbital/contacts/ground_network/station_calendar/provider_counteroffer_import_readiness_summary_spec",
       "orbital/contacts/ground_network/station_calendar/provider_counteroffer_plan_impact_summary_spec",
       "orbital/contacts/ground_network/station_calendar/provider_counteroffer_report_spec",
       "orbital/contacts/ground_network/station_calendar/provider_counteroffer_review_summary_spec",
       "orbital/contacts/ground_network/station_calendar/provider_spec",
       "orbital/contacts/ground_network/station_calendar/report_spec",
       "orbital/contacts/ground_network/station_calendar/reservation_hold_import_readiness_summary_spec",
       "orbital/contacts/ground_network/station_calendar/reservation_hold_summary_spec",
       "orbital/contacts/ground_network/station_calendar/reservation_report_spec",
       "orbital/contacts/ground_network/station_calendar/reservation_review_summary_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/contacts/artifact_catalog"
     ]
   ]}
]
