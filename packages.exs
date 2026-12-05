# The package registry: which packages may depend on which. Checked by `mix orbital.packages`
# (and by tools/gate). See refactor/PLAN.md "Allowed package dependencies" and the root README.
#
# One entry per line, sorted by package name. Options:
#   deps:         packages this one may depend on; direct deps must lie in their transitive closure
#                 (:runtime = every non-dev-only package, :any = every package)
#   legacy:       a package of the pre-decomposition layout; `mix orbital.packages --strict` fails
#                 while any legacy entry remains
#   transitional: [{dep, "removed by <NODE>"}] temporary extra edges; also fail --strict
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
     :orbital_contacts,
     :orbital_lineage,
     :orbital_optimization,
     :orbital_studies,
     :orbital_timeline
   ]},
  {:orbital_campaign_evidence, deps: [:orbital_campaign]},
  {:orbital_contacts, deps: [:orbital_resources]},
  {:orbital_core, legacy: true, deps: [:orbital_artifact]},
  {:orbital_dynamics, legacy: true, deps: :runtime},
  {:orbital_events, deps: [:orbital_astro]},
  {:orbital_evidence, dev_only: true, deps: :any},
  {:orbital_foundation, deps: [:orbital_artifact]},
  {:orbital_governance, deps: [:orbital_artifact]},
  {:orbital_lineage, deps: [:orbital_artifact]},
  {:orbital_link, deps: [:orbital_foundation]},
  {:orbital_mission_analysis,
   deps: [:orbital_artifact, :orbital_events], transitional: [{:orbital_core, "removed by E3"}]},
  {:orbital_mission_reference,
   deps: [:orbital_mission_analysis, :orbital_reflector],
   transitional: [{:orbital_core, "removed by E3"}]},
  {:orbital_mission_verification,
   deps: [:orbital_foundation], transitional: [{:orbital_core, "removed by E3"}]},
  {:orbital_optimization, deps: [:orbital_astro]},
  {:orbital_orbit_data, deps: [:orbital_astro]},
  {:orbital_planning,
   legacy: true,
   deps: [:orbital_artifact, :orbital_core],
   transitional: [
     {:orbital_mission_reference, "removed by F-nodes (command_delivery_test moves)"},
     {:orbital_mission_verification, "removed by F-nodes (command_delivery_test moves)"}
   ]},
  {:orbital_propagators_nx,
   deps: [:orbital_astro], transitional: [{:orbital_core, "removed by E3"}]},
  {:orbital_reflector,
   deps: [:orbital_mission_analysis], transitional: [{:orbital_core, "removed by E3"}]},
  {:orbital_replanning, deps: [:orbital_campaign_evidence]},
  {:orbital_resources, deps: [:orbital_activity, :orbital_governance, :orbital_link]},
  {:orbital_review, deps: [:orbital_replanning]},
  {:orbital_studies, deps: [:orbital_events, :orbital_orbit_data, :orbital_resources]},
  {:orbital_timeline, deps: [:orbital_activity, :orbital_governance]},
  {:orbital_workbench, app: true, deps: :runtime}
]
