# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     # Moved contract helpers, specs and resource producers reference each other (BUG-R1-1, BUG-C5d-1, DEC-C5c-4).
     namespace_cycles: false,
     paths: [
       "orbital/contacts",
       "orbital_dynamics/communications",
       "orbital_dynamics/contracts"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital_dynamics/communications/command_window/report_spec",
       "orbital_dynamics/communications/contact_allocation/capacity_pack_summary_spec",
       "orbital_dynamics/communications/contact_allocation/provider_reservation_request_summary_spec",
       "orbital_dynamics/communications/contact_allocation/report_spec",
       "orbital_dynamics/communications/contact_allocation/reservation_conflict_summary_spec",
       "orbital_dynamics/communications/contact_allocation/station_pressure_summary_spec",
       "orbital_dynamics/communications/contact_allocation/summary_spec",
       "orbital_dynamics/communications/contact_contention/report_spec",
       "orbital_dynamics/communications/contact_contention/resolution_report_spec",
       "orbital_dynamics/communications/contact_contention/resolution_summary_spec",
       "orbital_dynamics/communications/contact_filter/report_spec",
       "orbital_dynamics/communications/contact_intent/summary_spec",
       "orbital_dynamics/communications/link_capacity/relay_data_path_summary_spec",
       "orbital_dynamics/communications/link_capacity/report_spec",
       "orbital_dynamics/communications/link_capacity/summary_spec",
       "orbital_dynamics/communications/station_calendar/precedence_summary_spec",
       "orbital_dynamics/communications/station_calendar/provider_counteroffer_import_readiness_summary_spec",
       "orbital_dynamics/communications/station_calendar/provider_counteroffer_plan_impact_summary_spec",
       "orbital_dynamics/communications/station_calendar/provider_counteroffer_report_spec",
       "orbital_dynamics/communications/station_calendar/provider_counteroffer_review_summary_spec",
       "orbital_dynamics/communications/station_calendar/provider_spec",
       "orbital_dynamics/communications/station_calendar/report_spec",
       "orbital_dynamics/communications/station_calendar/reservation_hold_import_readiness_summary_spec",
       "orbital_dynamics/communications/station_calendar/reservation_hold_summary_spec",
       "orbital_dynamics/communications/station_calendar/reservation_report_spec",
       "orbital_dynamics/communications/station_calendar/reservation_review_summary_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog, [paths: ["orbital_dynamics/contacts/artifact_catalog"]]}
]
