# The package registry: which packages may depend on which. Checked by `mix orbital.packages`
# (and by tools/gate). See the root README.
#
# One entry per line, sorted by package name. Options:
#   deps:         packages this one may depend on; direct deps must lie in their transitive closure
#                 (:runtime = every non-dev-only package, :any = every package)
#   legacy:       a package of the pre-decomposition layout; `mix orbital.packages --strict` fails
#                 while any legacy entry remains
#   transitional: [{dep, "reason"}] temporary extra edges; also fail --strict
#   dev_only:     only dependable on with `only: [:dev, :test]`
#   app:          an application, never a dependency
[
  {:orbital_activity, deps: [:orbital_foundation]},
  {:orbital_artifact, deps: []},
  {:orbital_assurance, deps: [:orbital_artifact]},
  {:orbital_astro, deps: [:orbital_assurance, :orbital_foundation]},
  {:orbital_bench, dev_only: true, deps: :any},
  {:orbital_cadence, deps: [:orbital_review]},
  {:orbital_campaign,
   deps: [
     :orbital_campaign_evidence,
     :orbital_optimization,
     :orbital_review,
     :orbital_studies
   ]},
  {:orbital_campaign_evidence,
   deps: [:orbital_contacts, :orbital_lineage, :orbital_orbit_data, :orbital_timeline]},
  {:orbital_ccsds, deps: [:orbital_foundation]},
  {:orbital_components, deps: [:orbital_artifact]},
  {:orbital_conjunction, deps: [:orbital_astro, :orbital_ccsds]},
  {:orbital_contacts, deps: [:orbital_resources]},
  {:orbital_data_storage, deps: [:orbital_artifact, :orbital_foundation]},
  {:orbital_dynamics,
   deps: [
     :orbital_activity,
     :orbital_artifact,
     :orbital_assurance,
     :orbital_astro,
     :orbital_bench,
     :orbital_cadence,
     :orbital_campaign,
     :orbital_ccsds,
     :orbital_components,
     :orbital_conjunction,
     :orbital_contacts,
     :orbital_estimation,
     :orbital_estimation_study,
     :orbital_events,
     :orbital_evidence,
     :orbital_foundation,
     :orbital_governance,
     :orbital_link,
     :orbital_maneuver_design,
     :orbital_propulsion,
     :orbital_mission_analysis,
     :orbital_mission_reference,
     :orbital_optimization,
     :orbital_orbit_data,
     :orbital_propagators_nx,
     :orbital_replanning,
     :orbital_resources,
     :orbital_review,
     :orbital_sgp4,
     :orbital_studies,
     :orbital_timeline
   ]},
  {:orbital_estimation, deps: [:orbital_astro, :orbital_ccsds]},
  {:orbital_estimation_study, deps: [:orbital_estimation, :orbital_studies]},
  {:orbital_events, deps: [:orbital_astro]},
  {:orbital_evidence, dev_only: true, deps: :any},
  {:orbital_fixtures, dev_only: true, deps: []},
  {:orbital_foundation, deps: [:orbital_artifact]},
  {:orbital_governance, deps: [:orbital_activity]},
  {:orbital_imager, deps: [:orbital_mission_analysis]},
  {:orbital_lineage, deps: [:orbital_artifact]},
  {:orbital_link, deps: [:orbital_foundation]},
  {:orbital_maneuver_design, deps: [:orbital_astro, :orbital_ccsds, :orbital_propulsion]},
  {:orbital_mission_analysis, deps: [:orbital_artifact, :orbital_data_storage, :orbital_events]},
  {:orbital_mission_reference,
   deps: [
     :orbital_components,
     :orbital_imager,
     :orbital_link,
     :orbital_mission_analysis,
     :orbital_propulsion,
     :orbital_reflector,
     :orbital_transceiver
   ]},
  {:orbital_mission_verification, deps: [:orbital_foundation]},
  {:orbital_optimization, deps: [:orbital_artifact, :orbital_astro, :orbital_foundation]},
  {:orbital_orbit_data, deps: [:orbital_astro, :orbital_ccsds]},
  {:orbital_propagators_nx, deps: [:orbital_astro]},
  {:orbital_propulsion, deps: [:orbital_components, :orbital_foundation]},
  {:orbital_reflector, deps: [:orbital_mission_analysis]},
  {:orbital_replanning, deps: [:orbital_campaign, :orbital_replanning_evidence]},
  {:orbital_replanning_evidence,
   deps: [:orbital_campaign_evidence, :orbital_contacts, :orbital_lineage]},
  {:orbital_resources,
   deps: [:orbital_activity, :orbital_data_storage, :orbital_governance, :orbital_link]},
  {:orbital_review, deps: [:orbital_campaign_evidence, :orbital_optimization]},
  {:orbital_sgp4, deps: [:orbital_orbit_data]},
  {:orbital_studies,
   deps: [
     :orbital_activity,
     :orbital_events,
     :orbital_optimization,
     :orbital_orbit_data,
     :orbital_resources
   ]},
  {:orbital_timeline, deps: [:orbital_activity, :orbital_governance]},
  {:orbital_transceiver, deps: [:orbital_link, :orbital_mission_analysis]},
  {:orbital_workbench, app: true, deps: :runtime}
]
