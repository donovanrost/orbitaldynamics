
# M4b: package graph and documentation

`mix orbital.packages --strict`: **PASS** ("Packages OK: 29 projects, 97 dependencies"). It failed before on the `orbital_dynamics` legacy entry and the two transitional `orbital_contacts` edges; no further warnings.

Changes to `packages.exs`:
- `orbital_dynamics`: `legacy: true, deps: :runtime` replaced by an explicit non-legacy entry (every runtime package its `mix.exs` lists, plus dev/test-only `orbital_bench`, `orbital_evidence`, `orbital_mission_reference`). All its mix.exs deps are kept: the top package is the distribution that bundles every runtime package (cadence, replanning and mission_analysis are bundled, not called directly).
- `orbital_contacts`: both `transitional` entries removed. `command_delivery_test.exs` moved to `packages/orbital_bench/test/orbital/bench/scheduling/command_delivery_test.exs` (module `Orbital.Bench.Scheduling.CommandDeliveryTest`); bench (any-dependency, dev/test only) gained `orbital_contacts`; contacts lost its test-only mission_reference / mission_verification deps and its `elixirc_paths`. 14 tests pass in bench.

Documentation: README for each of the 28 packages (purpose, main modules, workspace deps, extension points, test commands; generator in `refactor/scripts/M4b/readmes.py`), the top package README's package role and stale paths, and a package map (layer table plus mermaid graph) in the root README.

Graph (`mix orbital.packages --graph`):

```mermaid
graph TD
  orbital_activity[orbital_activity]
  orbital_artifact[orbital_artifact]
  orbital_assurance[orbital_assurance]
  orbital_astro[orbital_astro]
  orbital_bench{{orbital_bench}}
  orbital_cadence[orbital_cadence]
  orbital_campaign[orbital_campaign]
  orbital_campaign_evidence[orbital_campaign_evidence]
  orbital_contacts[orbital_contacts]
  orbital_dynamics[orbital_dynamics]
  orbital_events[orbital_events]
  orbital_evidence{{orbital_evidence}}
  orbital_foundation[orbital_foundation]
  orbital_governance[orbital_governance]
  orbital_lineage[orbital_lineage]
  orbital_link[orbital_link]
  orbital_mission_analysis[orbital_mission_analysis]
  orbital_mission_reference[orbital_mission_reference]
  orbital_mission_verification[orbital_mission_verification]
  orbital_optimization[orbital_optimization]
  orbital_orbit_data[orbital_orbit_data]
  orbital_propagators_nx[orbital_propagators_nx]
  orbital_reflector[orbital_reflector]
  orbital_replanning[orbital_replanning]
  orbital_resources[orbital_resources]
  orbital_review[orbital_review]
  orbital_studies[orbital_studies]
  orbital_timeline[orbital_timeline]
  orbital_workbench([orbital_workbench])
  orbital_activity --> orbital_artifact
  orbital_activity --> orbital_foundation
  orbital_assurance --> orbital_artifact
  orbital_astro --> orbital_assurance
  orbital_astro --> orbital_foundation
  orbital_bench --> orbital_artifact
  orbital_bench --> orbital_astro
  orbital_bench --> orbital_contacts
  orbital_bench --> orbital_foundation
  orbital_bench --> orbital_mission_analysis
  orbital_bench --> orbital_mission_reference
  orbital_bench --> orbital_mission_verification
  orbital_bench --> orbital_propagators_nx
  orbital_bench --> orbital_reflector
  orbital_bench --> orbital_studies
  orbital_cadence --> orbital_review
  orbital_campaign --> orbital_campaign_evidence
  orbital_campaign --> orbital_optimization
  orbital_campaign --> orbital_review
  orbital_campaign --> orbital_studies
  orbital_campaign_evidence --> orbital_contacts
  orbital_campaign_evidence --> orbital_lineage
  orbital_campaign_evidence --> orbital_orbit_data
  orbital_campaign_evidence --> orbital_timeline
  orbital_contacts --> orbital_resources
  orbital_dynamics --> orbital_activity
  orbital_dynamics --> orbital_artifact
  orbital_dynamics --> orbital_assurance
  orbital_dynamics --> orbital_astro
  orbital_dynamics -.-> orbital_bench
  orbital_dynamics --> orbital_cadence
  orbital_dynamics --> orbital_campaign
  orbital_dynamics --> orbital_contacts
  orbital_dynamics --> orbital_events
  orbital_dynamics -.-> orbital_evidence
  orbital_dynamics --> orbital_foundation
  orbital_dynamics --> orbital_governance
  orbital_dynamics --> orbital_link
  orbital_dynamics --> orbital_mission_analysis
  orbital_dynamics -.-> orbital_mission_reference
  orbital_dynamics --> orbital_optimization
  orbital_dynamics --> orbital_orbit_data
  orbital_dynamics --> orbital_propagators_nx
  orbital_dynamics --> orbital_replanning
  orbital_dynamics --> orbital_resources
  orbital_dynamics --> orbital_review
  orbital_dynamics --> orbital_studies
  orbital_dynamics --> orbital_timeline
  orbital_events --> orbital_assurance
  orbital_events --> orbital_astro
  orbital_evidence --> orbital_artifact
  orbital_evidence --> orbital_astro
  orbital_evidence --> orbital_events
  orbital_evidence --> orbital_foundation
  orbital_evidence --> orbital_mission_analysis
  orbital_foundation --> orbital_artifact
  orbital_governance --> orbital_activity
  orbital_lineage --> orbital_artifact
  orbital_link --> orbital_artifact
  orbital_link --> orbital_foundation
  orbital_mission_analysis --> orbital_artifact
  orbital_mission_analysis --> orbital_events
  orbital_mission_reference --> orbital_mission_analysis
  orbital_mission_reference --> orbital_reflector
  orbital_mission_verification --> orbital_foundation
  orbital_optimization --> orbital_artifact
  orbital_optimization --> orbital_astro
  orbital_optimization --> orbital_foundation
  orbital_orbit_data --> orbital_artifact
  orbital_orbit_data --> orbital_assurance
  orbital_orbit_data --> orbital_astro
  orbital_orbit_data --> orbital_foundation
  orbital_propagators_nx --> orbital_assurance
  orbital_propagators_nx --> orbital_astro
  orbital_reflector --> orbital_mission_analysis
  orbital_replanning --> orbital_campaign
  orbital_resources --> orbital_activity
  orbital_resources --> orbital_governance
  orbital_resources --> orbital_link
  orbital_review --> orbital_campaign_evidence
  orbital_review --> orbital_optimization
  orbital_studies --> orbital_activity
  orbital_studies --> orbital_artifact
  orbital_studies --> orbital_assurance
  orbital_studies --> orbital_astro
  orbital_studies --> orbital_events
  orbital_studies --> orbital_foundation
  orbital_studies --> orbital_optimization
  orbital_studies --> orbital_orbit_data
  orbital_studies --> orbital_resources
  orbital_timeline --> orbital_activity
  orbital_timeline --> orbital_governance
  orbital_workbench --> orbital_astro
  orbital_workbench --> orbital_events
  orbital_workbench --> orbital_foundation
  orbital_workbench --> orbital_mission_analysis
  orbital_workbench --> orbital_mission_reference
```

Gate: `tools/gate orbital_artifact` PASS (113 steps).
