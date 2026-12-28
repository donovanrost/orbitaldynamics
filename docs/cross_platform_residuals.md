# Cross-platform validation residuals

All three live runs passed. The 234 reference fixtures reproduced byte for byte.
Across the [model report](model_validation_report.md) and the underlying access and
eclipse verifier, 3544 scalar fields differed. The
[measurement file](../packages/orbital_evidence/priv/validation/residuals.json)
records triples in mac, arm64, amd64 order, plus the extreme pair, units and applicable budgets.

| Run | OS | Target | C library | Build (s) | Warm corpus (s) |
|---|---|---|---|---:|---:|
| mac | macOS 26.6.2 | aarch64-apple-darwin | libSystem | 2 (incremental) | 4.193978 |
| arm64 | Linux | aarch64-unknown-linux-gnu | glibc 2.41 | 14 (incremental) | 4.31954 |
| amd64 | Linux | x86_64-pc-linux-gnu | glibc 2.41 | 197 (incremental) | 95.05682 |

The clean verification run used an incremental macOS build (3 s) and fresh
Linux builds (116 s on arm64 and 1200 s on amd64). Warm validation took
4.245016 s, 5.136342 s and 95.687745 s respectively.
Its source digest was `458007614078205e51f6f88c9995aef9952b743eb2df23437121740b1485d9f3`.

Build time includes setup and compilation. Warm wall time covers live fixture
generation, model regeneration, a second independent call to the
native verifier and validation. It excludes VM startup and writing the capture.
Both Linux runs use Debian trixie for matching compiler and runtime libraries.
The [image recipe](../tools/cross_platform/Dockerfile) pins the indexes for
Elixir 1.20.4, OTP 29.0.5 and Rust 1.100.0 and lists each platform manifest.
Linux also builds the optional gravity field and platform kernels, alongside
the standard native dependencies and EXLA. The corpus does not exercise EXLA.
The amd64 guest ran under
QEMU on Apple silicon (`/proc/1/exe` reported `/opt/orb/qemu-x86_64`).
Its kernel CPU listing describes
ARM, while the guest loader reports x86-64-v3 support. Neither identifies the
executed math function variant. These measurements do not cover physical x86,
Windows, musl or other library versions.

## Regression rule

Each platform must first pass the original independent acceptance checks. For each
floating statistic, compare the live value with its frozen value using an absolute
allowance of **4 × (largest − smallest)** across the three runs, without decimal
rounding. The factor reserves two bits as an engineering hedge. Three observations
give only a lower bound on possible variation. A zero spread requires equality.
Measure ratios directly against a unit budget. Diagnostics have no scientific bound.
For worst epochs and limiting samples accept only the recorded alternatives.
Catalog validation checks each report's derived hashes before payload comparison.
Input identities, configurations, discrete outcomes and counts remain exact.
The local compiler name is build metadata. Calibration requires matching
toolchains, while ordinary tests accept another nonempty compiler name.

The [fixture audit](../tools/cross_platform/fixture_basis.json) identifies the previous
tolerances. All 58 internal scalar and vector checks with slack reproduced their
expectations exactly on every platform. Four times their largest component error
is zero. The independent mass sums and rate × usable duration retain their budgets.
All 6,524 native checks are graded against their own policies. Their individual
differences are diagnostic, while the frozen report grades their grouped maxima.

## Investigation

A drift allowance above 1% of a scientific bound triggers review. The table lists
every such statistic, including dimensionless ratios of the same measurements.

| Case | Field | Unit | Spread | Budget | Allowance / budget |
|---|---|---|---:|---:|---:|
| `source/erfa.environment.earth_rotation.cio` | `groups/xys06a.s/max_error` | rad | 1.6073773663130434e-20 | 1.0e-18 | 6.43% |
| `source/erfa.environment.earth_rotation.cio` | `groups/xys06a.y/max_error` | rad | 5.551115123125783e-17 | 1.0e-15 | 22.204% |
| `source/erfa.geometry.wgs84_station` | `groups/hd2ae.e/max_error` | rad | 5.551115123125783e-17 | 1.0e-14 | 2.22% |
| `trajectory/vallado.sgp4/teme.20413.32` | `quantities/position_component/margin` | ratio | 0.005476176738739014 | 1 | 2.19% |
| `trajectory/vallado.sgp4/teme.20413.32` | `quantities/position_component/max` | m | 1.0952353477478027e-6 | 0.0002 | 2.19% |

The ERFA routine tolerances target floating-point agreement. The spread in
the Y pole coordinate residual equals 2⁻⁵⁴ rad. The experiment did not isolate
the intermediate responsible for that difference. The long
Vallado orbit amplifies small trigonometric differences over the extended arc.
The two STM peak samples exchange rank near the rounding floor. Neither change
affects the grade. Between the two Linux architectures only the third dilution
maximum differs, by 1.11e-16 in relative error.

### Cost of a common math implementation

A Rust-only trial used libm 0.2.16 for SGP4 sine, cosine, atan2 and powf
and Earth orientation sine and cosine. The 166 Vallado differences between
macOS and Linux ARM disappeared. All 3,234 access and eclipse differences and
all differing ERFA groups remained. These calculations also call VM math.

The [catalog benchmark](../packages/orbital_sgp4/dev/catalog_bench.exs) used
2,000 objects, 120 one-minute epochs, 200-object tiles and two schedulers on
macOS. Three alternating baseline and trial runs each discarded the first
batch and kept five warm batches. The median for 240,000 states increased from
38,368 to 56,280 microseconds. Throughput fell 31.8%, from 6.255 to 4.264 million
states/s. Removing a micrometre of within-budget variation does not justify that cost.

In a separate diagnostic run on both ARM hosts, substituting Rust libm 0.2.16
for scalar and paired trigonometry, powers, exponentials, logarithms and error
functions removed the Earth orientation, station, propagation, STM and native
event differences. Paired sine and cosine mattered. Without substituting that
pair on macOS, the extended orbit still differed by 1.095 micrometres. With
the pair, both maxima were 0.00011545047163963318 m. Only two external group
differences remained, in dilution and three-dimensional collision counts,
each 2.22e-16 in relative error. Their exact source remains unresolved.
The substitution changed seven internal drag checks on macOS. They agreed
exactly with the standard math libraries on the three measured platforms.
Recheck them when changing math libraries.

- `fixture.propagator.j2_drag.earth_400km_24h_step_convergence` covers
  `coarse_final_position_km`, `coarse_final_velocity_km_s`,
  `fine_final_position_km`, `fine_final_velocity_km_s`,
  `coarse_fine_position_delta_km` and `coarse_fine_velocity_delta_km_s`.
- `fixture.propagator.two_body_drag.earth_400km_600s` covers `final_velocity_km_s`.


A library cannot choose the math implementation of its host VM.
Production math is unchanged.
Rust libm does not guarantee correct rounding. The [glibc accuracy goals](https://sourceware.org/glibc/manual/latest/html_node/Errors-in-Math-Functions.html)
allow last-bit differences for ordinary transcendental functions.

## Rerun

On macOS arm64 with the repository toolchain, Rust 1.100.0, Docker and amd64
emulation, run `tools/cross_platform/run` from the root with a clean checkout.
This manual check uses the staged source tree and builds one Linux target at a
time. Network access is needed for image and dependency setup. The corpus runs
offline. No container is started by the test suite. Stage all source edits
first, including new files under `packages/` and `tools/`.

Verification exits 0 when measurements and source identity reproduce. It
checks measurements first. Changed measurements or failed validation exit 1.
Exit 2 means the measurements reproduced on a different source tree.
Invalid command arguments exit 64.
Captures from different trees cannot be combined in either mode.

For faster repeats, `tools/cross_platform/run verify --reuse-build` uses
per-architecture Docker volumes for Mix build products and dependencies.
The first run populates the caches. Source extraction is always fresh.
This mode skips the two optional kernel builds. To reproduce incremental
captures use `tools/cross_platform/run measure --reuse-build`.
Reusing builds preserves the last clean timings and their source digest
only when the measurements match. Changed results need a clean run.

For a deliberate recalibration run `tools/cross_platform/run measure`. Inspect the
three captures, candidate JSON and Markdown in `tmp/residuals/`. Review all
changed fields and budget fractions before copying the two generated files to
their tracked paths. Stage them, then rerun verification. The source digest
covers package code, locked inputs, fixtures and truth bundles, excluding this
evidence and Markdown. Verification compares measurements separately from timings.

## Case maxima

Each row reports the number of changed scalar fields and the largest absolute
difference **per unit**. Arrows run from minimum to maximum, with ties resolved
in capture order. Rank entries describe the time separation in seconds between
competing maxima. Curated model sources repeat the corresponding fixture checks.

| Case | Changed | Maximum by unit and platform pair |
|---|---:|---|
| `fixture/fixture.artifact.accepted_planning_state.oem` | 0 | 0 |
| `fixture/fixture.artifact.accepted_planning_state.opm` | 0 | 0 |
| `fixture/fixture.artifact.accepted_planning_state.simple` | 0 | 0 |
| `fixture/fixture.artifact.activity_template.v1` | 0 | 0 |
| `fixture/fixture.artifact.approval_requirement.v2` | 0 | 0 |
| `fixture/fixture.artifact.authority_context.v2` | 0 | 0 |
| `fixture/fixture.artifact.avoidance_trade_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.backend_acceptance_policy.v1` | 0 | 0 |
| `fixture/fixture.artifact.branch_comparison_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.campaign_plan.leo_constellation_v1` | 0 | 0 |
| `fixture/fixture.artifact.campaign_plan_search_trace.v1` | 0 | 0 |
| `fixture/fixture.artifact.campaign_repair.leo_constellation_v2` | 0 | 0 |
| `fixture/fixture.artifact.campaign_request_lint.v1` | 0 | 0 |
| `fixture/fixture.artifact.campaign_strategy.leo_constellation_v3` | 0 | 0 |
| `fixture/fixture.artifact.candidate_activity.v2` | 0 | 0 |
| `fixture/fixture.artifact.candidate_diff_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.candidate_diff_row.v1` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.candidate_rejection_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.candidate_scoped_operational_readiness_selection_challenge` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.candidate_scoped_quality_gate_selection_challenge` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.constraint_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.contact_allocation_contradiction_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.contact_allocation_resource_selection_challenge` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.contact_contention_cross_station_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.contact_filter_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.contact_intent_direction_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.freshness_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.link_capacity_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.objective_gap_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.operational_readiness_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.operational_readiness_selection_challenge` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.quality_gate_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.quality_gate_unavailable_resource_selection_challenge` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.refresh_budget_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.resource_filter_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.resource_projection_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.resource_provenance_v1` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.station_calendar_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.timeline_activity_lifecycle_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.timeline_activity_precondition_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.timeline_lifecycle_state_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.timeline_transition_application_replay` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh.v2` | 0 | 0 |
| `fixture/fixture.artifact.candidate_refresh_execution.v2` | 0 | 0 |
| `fixture/fixture.artifact.candidate_rejection_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.capability_catalog.v1` | 0 | 0 |
| `fixture/fixture.artifact.command_window_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.component_binding.v1` | 0 | 0 |
| `fixture/fixture.artifact.component_fidelity_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.component_record.v1` | 0 | 0 |
| `fixture/fixture.artifact.conjunction_screening_report.v4` | 0 | 0 |
| `fixture/fixture.artifact.constraint_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_capacity_pack_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_provider_reservation_request_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_report.reduced_capacity_pack` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_reservation_conflict_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_station_pressure_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_allocation_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_contention_report.cross_station_spacecraft` | 0 | 0 |
| `fixture/fixture.artifact.contact_contention_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_contention_resolution_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_contention_resolution_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_filter_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_intent.v2` | 0 | 0 |
| `fixture/fixture.artifact.contact_intent_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.data_budget.v1` | 0 | 0 |
| `fixture/fixture.artifact.delta_v_budget.v1` | 0 | 0 |
| `fixture/fixture.artifact.downlink_link_budget.v1` | 0 | 0 |
| `fixture/fixture.artifact.downlink_pass_capacity.v1` | 0 | 0 |
| `fixture/fixture.artifact.environment_model_capability.analytic_sun` | 0 | 0 |
| `fixture/fixture.artifact.environment_model_capability.constant_earth_rotation` | 0 | 0 |
| `fixture/fixture.artifact.environment_provider_capability.analytic_sun` | 0 | 0 |
| `fixture/fixture.artifact.environment_provider_capability.constant_earth_rotation` | 0 | 0 |
| `fixture/fixture.artifact.environment_provider_capability.exponential_atmosphere` | 0 | 0 |
| `fixture/fixture.artifact.environment_provider_capability.tabular_earth_orientation` | 0 | 0 |
| `fixture/fixture.artifact.event_comparison.v1` | 0 | 0 |
| `fixture/fixture.artifact.execution_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.freshness_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.invalidated_candidate.v1` | 0 | 0 |
| `fixture/fixture.artifact.link_capacity_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.link_capacity_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.local_search_optimization_certificate.v1` | 0 | 0 |
| `fixture/fixture.artifact.maneuver_design_plan.v1` | 0 | 0 |
| `fixture/fixture.artifact.maneuver_execution_delta.v1` | 0 | 0 |
| `fixture/fixture.artifact.maneuver_recommendation.v1` | 0 | 0 |
| `fixture/fixture.artifact.maneuver_review_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.manifest_field_reference.v1` | 0 | 0 |
| `fixture/fixture.artifact.model_acceptance_report.operational_import` | 0 | 0 |
| `fixture/fixture.artifact.model_fidelity_declaration.v1` | 0 | 0 |
| `fixture/fixture.artifact.model_validation_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.monte_carlo_reproducibility_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.objective_satisfaction_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.objective_tradeoff_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.od_filter_history.v1` | 0 | 0 |
| `fixture/fixture.artifact.od_residuals.v1` | 0 | 0 |
| `fixture/fixture.artifact.od_solution.v1` | 0 | 0 |
| `fixture/fixture.artifact.operating_conditions.v1` | 0 | 0 |
| `fixture/fixture.artifact.operational_execution_boundary_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_import_eligibility_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_import_readiness_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_operator_training_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_schema_validation_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_unavailable_resource_summary.resource_projection_v1` | 0 | 0 |
| `fixture/fixture.artifact.operational_quality_gate_unavailable_resource_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_readiness_gate_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_readiness_report.resource_pressure_v1` | 0 | 0 |
| `fixture/fixture.artifact.operational_readiness_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.operational_timeline_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.operator_review_package.resource_pressure_v1` | 0 | 0 |
| `fixture/fixture.artifact.operator_review_package.resource_projection_battery_handoff_v1` | 0 | 0 |
| `fixture/fixture.artifact.operator_review_package.v2` | 0 | 0 |
| `fixture/fixture.artifact.optimizer_contract.v1` | 0 | 0 |
| `fixture/fixture.artifact.pareto_frontier_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.plan_delta.v2` | 0 | 0 |
| `fixture/fixture.artifact.planned_activity.v2` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.command_contact_authority` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.conservative_ops` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.contact_command_review` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.default` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.degraded_payload_guard` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.ground_network_allocation` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.maneuver_authority` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.operator_review_queue_authority` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.organization_adapter` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.resource_projection_authority` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.timeline_protection` | 0 | 0 |
| `fixture/fixture.artifact.policy_bundle.v2` | 0 | 0 |
| `fixture/fixture.artifact.policy_decision.v2` | 0 | 0 |
| `fixture/fixture.artifact.proposed_contact.v2` | 0 | 0 |
| `fixture/fixture.artifact.provider_counteroffer_import_readiness_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.provider_counteroffer_plan_impact_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.provider_counteroffer_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.provider_counteroffer_review_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.quality_gate_report.resource_pressure_v1` | 0 | 0 |
| `fixture/fixture.artifact.quality_gate_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.ranking_comparison_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.realized_activity.v2` | 0 | 0 |
| `fixture/fixture.artifact.realized_state_snapshot.v3` | 0 | 0 |
| `fixture/fixture.artifact.reference_trajectory_comparison.v1` | 0 | 0 |
| `fixture/fixture.artifact.reference_trajectory_comparison.v2` | 0 | 0 |
| `fixture/fixture.artifact.refresh_budget_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.refreshed_window.v1` | 0 | 0 |
| `fixture/fixture.artifact.relay_data_path_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.remaining_horizon.v1` | 0 | 0 |
| `fixture/fixture.artifact.resource_filter_report.stale_resource_summary_margins` | 0 | 0 |
| `fixture/fixture.artifact.resource_filter_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.resource_filter_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.resource_projection_flow_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.resource_projection_report.battery_handoff_v1` | 0 | 0 |
| `fixture/fixture.artifact.resource_projection_report.stale_resource_summary_margins` | 0 | 0 |
| `fixture/fixture.artifact.resource_projection_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.resource_state_trace.v1` | 0 | 0 |
| `fixture/fixture.artifact.resource_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.candidate_refresh_orbit_data_v1` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.candidate_refresh_v1` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.ground_track_crossings` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.leo_access_demo` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.leo_access_demo_manifest` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.leo_constellation_campaign` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.leo_dispersion_monte_carlo` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.mission_plan_checkout` | 0 | 0 |
| `fixture/fixture.artifact.result_artifact.raise_apogee_search` | 0 | 0 |
| `fixture/fixture.artifact.scheduler_handoff_manifest.resource_pressure_v1` | 0 | 0 |
| `fixture/fixture.artifact.scheduler_handoff_manifest.resource_projection_battery_handoff_v1` | 0 | 0 |
| `fixture/fixture.artifact.scheduler_handoff_manifest.v2` | 0 | 0 |
| `fixture/fixture.artifact.schema_migration_report.deprecated_campaign_plan` | 0 | 0 |
| `fixture/fixture.artifact.schema_migration_report.future_campaign_plan` | 0 | 0 |
| `fixture/fixture.artifact.schema_validation_batch_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.schema_validation_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.score_term_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.source_window_lineage.v1` | 0 | 0 |
| `fixture/fixture.artifact.spacecraft_design.v2` | 0 | 0 |
| `fixture/fixture.artifact.spacecraft_design_compilation.v2` | 0 | 0 |
| `fixture/fixture.artifact.spacecraft_mass_budget.v1` | 0 | 0 |
| `fixture/fixture.artifact.spacecraft_state_estimate.v1` | 0 | 0 |
| `fixture/fixture.artifact.station_calendar_precedence_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.station_calendar_provider.v1` | 0 | 0 |
| `fixture/fixture.artifact.station_calendar_report.stale_provider_reservation_hold` | 0 | 0 |
| `fixture/fixture.artifact.station_calendar_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.station_keeping_plan.v1` | 0 | 0 |
| `fixture/fixture.artifact.station_reservation_hold_import_readiness_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.station_reservation_hold_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.station_reservation_report.stale_provider_reservation_hold` | 0 | 0 |
| `fixture/fixture.artifact.station_reservation_review_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.strategy_branch.v2` | 0 | 0 |
| `fixture/fixture.artifact.strategy_recommendation.v3` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.distributed_chunk_sweep` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.distributed_concurrency_sweep` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.distributed_diagnostic_sweep` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.distributed_monte_carlo_chunked` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.distributed_monte_carlo_scaling` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.monte_carlo_scaling` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.nx_study_benchmark` | 0 | 0 |
| `fixture/fixture.artifact.study_benchmark.v1` | 0 | 0 |
| `fixture/fixture.artifact.study_checkpoint.v2` | 0 | 0 |
| `fixture/fixture.artifact.study_manifest_lint.v1` | 0 | 0 |
| `fixture/fixture.artifact.subsystem_model_capability.battery` | 0 | 0 |
| `fixture/fixture.artifact.subsystem_model_capability.storage` | 0 | 0 |
| `fixture/fixture.artifact.timeline_activity_approval_state.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_activity_lifecycle_state.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_activity_precondition_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_activity_state.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_activity_status_state.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_dependency_impact_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_diff_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_diff_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_feedback_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_integrity_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_lifecycle_state_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_preservation_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_preservation_status.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_publication_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_revision.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_transition_application_report.v2` | 0 | 0 |
| `fixture/fixture.artifact.timeline_transition_application_selected_integrity.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_transition_application_selected_integrity_summary.v1` | 0 | 0 |
| `fixture/fixture.artifact.timeline_transition_application_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.tracking_input.v1` | 0 | 0 |
| `fixture/fixture.artifact.validation_check.v1` | 0 | 0 |
| `fixture/fixture.artifact.validation_record.v1` | 0 | 0 |
| `fixture/fixture.artifact.validation_reference_report.v1` | 0 | 0 |
| `fixture/fixture.artifact.validation_safety_case_summary.v2` | 0 | 0 |
| `fixture/fixture.artifact.validation_tolerance_policy.v1` | 0 | 0 |
| `fixture/fixture.event.access.equator_overhead_120s` | 0 | 0 |
| `fixture/fixture.event.eclipse.cylindrical_shadow_120s` | 0 | 0 |
| `fixture/fixture.event.ground_track.latitude_equator_60s` | 0 | 0 |
| `fixture/fixture.event.target_visibility.equator_overhead_120s` | 0 | 0 |
| `fixture/fixture.force_model.atmospheric_drag.earth_400km` | 0 | 0 |
| `fixture/fixture.j2.circular_leo_600s` | 0 | 0 |
| `fixture/fixture.propagator.j2_drag.earth_400km_24h_step_convergence` | 0 | 0 |
| `fixture/fixture.propagator.two_body_drag.earth_400km_600s` | 0 | 0 |
| `fixture/fixture.two_body.circular_leo_600s` | 0 | 0 |
| `native` | 3234 | `checks/access_timing.propagator_coupled_error_contract/evidence/convergence/boundaries/1/root_bracket_before_margin_deg` 2.042810365310288e-14 deg (arm64 → mac)<br>`checks/state.21600.position_m/max_abs_error` 5.145557224750519e-8 m (mac → arm64)<br>`checks/state.20670.velocity_m_s/max_abs_error` 3.9108272176235914e-11 m/s (mac → arm64)<br>`event_comparisons/eclipse/rules/eclipse/pairs/6/ratio` 7.275957614183426e-7 ratio (arm64 → mac)<br>`checks/eclipse.7.epoch_s/error` 7.275957614183426e-12 s (arm64 → mac) |
| `source/cara.alfano_2009` | 1 | `groups/alfano.*.relative_error/max_error` 6.661338147750939e-16 ratio (mac → arm64) |
| `source/cara.dilution_maximum` | 1 | `groups/OmitronTestCase_Test03_MaxIntrackSigma.relative_maximum/max_error` 2.220446049250313e-16 ratio (mac → arm64) |
| `source/cara.linear_conj_duration` | 0 | 0 |
| `source/cara.nc3d_alfano` | 12 | `groups/Spreadsheet11.relative_count/max_error` 2.3394512993490935e-9 ratio (arm64 → mac) |
| `source/cara.nc3d_workbook` | 53 | `groups/000043613_conj_000043712_20221015_083008_20221009_220335.relative_count/max_error` 1.6244690037581222e-9 ratio (mac → arm64) |
| `source/cara.offset_variation` | 0 | 0 |
| `source/cara.pc_circle_sweep` | 0 | 0 |
| `source/cara.pc_test_case_cdms` | 1 | `groups/cdm.*.relative_error/max_error` 2.220446049250313e-16 ratio (mac → arm64) |
| `source/erfa.environment.earth_rotation.cio` | 5 | `groups/c2t06a.32/max_error` 5.551115123125783e-17 matrix element (mac → arm64)<br>`groups/xys06a.y/max_error` 5.551115123125783e-17 rad (mac → arm64) |
| `source/erfa.environment.earth_rotation.teme` | 0 | 0 |
| `source/erfa.environment.frames.equinox` | 2 | `groups/ee06a.value/max_error` 2.168404344971009e-19 rad (mac → arm64) |
| `source/erfa.geometry.geodetic_conversion` | 0 | 0 |
| `source/erfa.geometry.wgs84_station` | 1 | `groups/hd2ae.e/max_error` 5.551115123125783e-17 rad (mac → arm64) |
| `source/erfa.time.scales` | 0 | 0 |
| `source/external_truth.orekit_13_1_7.earth_j2_drag_rk4_10s_access_eclipse_6h` | 1 | `groups/state.*.position_m/max_error` 1.862645149230957e-9 m (mac → arm64) |
| `source/fixture.event.access.equator_overhead_120s` | 0 | 0 |
| `source/fixture.event.eclipse.cylindrical_shadow_120s` | 0 | 0 |
| `source/fixture.event.ground_track.latitude_equator_60s` | 0 | 0 |
| `source/fixture.event.target_visibility.equator_overhead_120s` | 0 | 0 |
| `source/fixture.force_model.atmospheric_drag.earth_400km` | 0 | 0 |
| `source/fixture.j2.circular_leo_600s` | 0 | 0 |
| `source/fixture.propagator.j2_drag.earth_400km_24h_step_convergence` | 0 | 0 |
| `source/fixture.propagator.two_body_drag.earth_400km_600s` | 0 | 0 |
| `source/fixture.two_body.circular_leo_600s` | 0 | 0 |
| `source/frames.environment.earth_rotation.cio` | 0 | 0 |
| `source/frames.environment.earth_rotation.teme` | 0 | 0 |
| `source/frames.environment.frames.equinox` | 0 | 0 |
| `source/frames.time.scales` | 0 | 0 |
| `source/geodetic.custom.distant` | 0 | 0 |
| `source/geodetic.custom.interior` | 0 | 0 |
| `source/geodetic.custom.orbit` | 0 | 0 |
| `source/geodetic.flat.distant` | 0 | 0 |
| `source/geodetic.flat.interior` | 0 | 0 |
| `source/geodetic.flat.orbit` | 0 | 0 |
| `source/geodetic.grs80.distant` | 0 | 0 |
| `source/geodetic.grs80.interior` | 0 | 0 |
| `source/geodetic.grs80.orbit` | 0 | 0 |
| `source/geodetic.oblate.distant` | 0 | 0 |
| `source/geodetic.oblate.interior` | 0 | 0 |
| `source/geodetic.oblate.orbit` | 0 | 0 |
| `source/geodetic.sphere.distant` | 0 | 0 |
| `source/geodetic.sphere.interior` | 0 | 0 |
| `source/geodetic.sphere.orbit` | 0 | 0 |
| `source/geodetic.wgs72.distant` | 0 | 0 |
| `source/geodetic.wgs72.interior` | 0 | 0 |
| `source/geodetic.wgs72.orbit` | 0 | 0 |
| `source/geodetic.wgs84.distant` | 0 | 0 |
| `source/geodetic.wgs84.interior` | 0 | 0 |
| `source/geodetic.wgs84.orbit` | 0 | 0 |
| `trajectory/orekit.dop853/adaptive_j2` | 0 | 0 |
| `trajectory/orekit.itrf_mission/end_to_end` | 1 | `quantities/velocity_norm/rms` 1.098258853651779e-14 m/s (arm64 → mac) |
| `trajectory/orekit.itrf_mission/frame_only` | 3 | `quantities/position_norm/rms` 4.027606048152832e-12 m (arm64 → mac)<br>`quantities/velocity_component/rms` 4.175880254430551e-14 m/s (mac → arm64) |
| `trajectory/orekit.itrf_mission/propagation` | 0 | 0 |
| `trajectory/orekit.itrf_mission/station` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/combined_eccentric_300x800km_i63_4deg_12h_step15s` | 2 | `quantities/velocity_component/rms` 1.0200768487024356e-14 m/s (arm64 → mac) |
| `trajectory/orekit.j2_drag_envelope/combined_equatorial_300km_3h_step10s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/combined_high_800km_i98deg_24h_step30s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/combined_low_250km_i28_5deg_1h_step5s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/combined_mid_650km_i75deg_18h_step20s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/combined_nominal_400km_i51_6deg_6h_step10s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/drag_only_zero_j2_300km_polar_6h_step10s` | 0 | 0 |
| `trajectory/orekit.j2_drag_envelope/j2_only_zero_density_500km_i45deg_6h_step10s` | 0 | 0 |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.vy` | 11 | `quantities/position_norm/max` 1.6442496551084762e-12 m (mac → arm64)<br>`quantities/velocity_norm/max` 9.05645609995793e-16 m/s (mac → arm64)<br>`quantities/velocity_component/worst_epoch_s` 1.8e3 rank (mac → arm64)<br>`quantities/position_component/margin` 1.3820056210533949e-4 ratio (mac → arm64) |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.vz` | 0 | 0 |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.x` | 10 | `quantities/position_norm/max` 1.1156544432626807e-12 m (mac → arm64)<br>`quantities/velocity_component/max` 1.942890293094024e-16 m/s (mac → arm64)<br>`quantities/position_component/margin` 7.389644451905042e-5 ratio (mac → arm64) |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.y` | 10 | `quantities/position_component/max` 3.608224830031759e-16 m (mac → arm64)<br>`quantities/velocity_component/max` 3.2526065174565133e-19 m/s (mac → arm64)<br>`quantities/position_component/margin` 3.608224830031759e-8 ratio (mac → arm64) |
| `trajectory/orekit.variational/combined_eccentric_300x800km_i63_4deg_12h_step15s.z` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.vy` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.vz` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.x` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.y` | 0 | 0 |
| `trajectory/orekit.variational/combined_equatorial_300km_3h_step10s.z` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.vy` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.vz` | 6 | `quantities/position_norm/max` 1.1007942735286188e-13 m (mac → arm64)<br>`quantities/velocity_norm/max` 1.2423348409582125e-16 m/s (arm64 → mac) |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.x` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.y` | 0 | 0 |
| `trajectory/orekit.variational/combined_high_800km_i98deg_24h_step30s.z` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.vy` | 2 | `quantities/velocity_component/rms` 1.105736470086977e-27 m/s (arm64 → mac) |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.vz` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.x` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.y` | 0 | 0 |
| `trajectory/orekit.variational/combined_low_250km_i28_5deg_1h_step5s.z` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.vy` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.vz` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.x` | 10 | `quantities/position_norm/rms` 1.0238361205140158e-12 m (mac → arm64)<br>`quantities/velocity_component/max` 1.1934897514720433e-15 m/s (arm64 → mac)<br>`quantities/velocity_component/margin` 1.1934897514720433e-4 ratio (arm64 → mac) |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.y` | 0 | 0 |
| `trajectory/orekit.variational/combined_mid_650km_i75deg_18h_step20s.z` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.vx` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.vy` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.vz` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.x` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.y` | 0 | 0 |
| `trajectory/orekit.variational/combined_nominal_400km_i51_6deg_6h_step10s.z` | 11 | `quantities/position_norm/max` 6.396617439550646e-15 m (arm64 → mac)<br>`quantities/velocity_component/max` 1.235990476633475e-17 m/s (arm64 → mac)<br>`quantities/velocity_component/worst_epoch_s` 900.0 rank (arm64 → mac)<br>`quantities/velocity_component/margin` 1.235990476633475e-6 ratio (arm64 → mac) |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.vx` | 0 | 0 |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.vy` | 0 | 0 |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.vz` | 1 | `quantities/velocity_norm/rms` 2.1984495474084098e-20 m/s (mac → arm64) |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.x` | 0 | 0 |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.y` | 0 | 0 |
| `trajectory/orekit.variational/drag_only_zero_j2_300km_polar_6h_step10s.z` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.Cd` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.vx` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.vy` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.vz` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.x` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.y` | 0 | 0 |
| `trajectory/orekit.variational/j2_only_zero_density_500km_i45deg_6h_step10s.z` | 0 | 0 |
| `trajectory/vallado.sgp4/gcrf.4632` | 0 | 0 |
| `trajectory/vallado.sgp4/gcrf.5` | 4 | `quantities/position_component/rms` 9.314215848726655e-10 m (arm64 → mac)<br>`quantities/velocity_component/rms` 8.173807600494418e-13 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/gcrf.8195` | 1 | `quantities/position_norm/rms` 2.65924322757113e-10 m (mac → arm64) |
| `trajectory/vallado.sgp4/itrf.4632` | 0 | 0 |
| `trajectory/vallado.sgp4/itrf.5` | 6 | `quantities/position_component/max` 9.313225746154785e-10 m (arm64 → mac)<br>`quantities/velocity_component/rms` 5.535419347973881e-13 m/s (mac → arm64)<br>`quantities/position_component/margin` 4.6566128730773926e-5 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/itrf.8195` | 3 | `quantities/position_norm/rms` 1.388032799914512e-10 m (mac → arm64)<br>`quantities/velocity_norm/rms` 1.1273009378478068e-13 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.11801.6` | 5 | `quantities/position_component/rms` 1.392941812209956e-9 m (mac → arm64)<br>`quantities/velocity_norm/rms` 4.9144064917844743e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.14128.7` | 5 | `quantities/position_norm/max` 8.108067952842305e-9 m (mac → arm64)<br>`quantities/velocity_norm/rms` 3.0613323801618764e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.16925.8` | 6 | `quantities/position_component/max` 3.725290298461914e-9 m (mac → arm64)<br>`quantities/velocity_component/rms` 8.246293773738641e-14 m/s (mac → arm64)<br>`quantities/position_component/margin` 3.725290298461914e-4 ratio (mac → arm64) |
| `trajectory/vallado.sgp4/teme.20413.32` | 10 | `quantities/position_norm/max` 1.1118780718446418e-6 m (arm64 → mac)<br>`quantities/velocity_component/max` 4.617959348252043e-10 m/s (arm64 → mac)<br>`quantities/position_component/margin` 0.005476176738739014 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.20413.9` | 4 | `quantities/position_component/rms` 1.3585453039810364e-9 m (arm64 → mac)<br>`quantities/velocity_component/rms` 4.250117610059707e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.21897.10` | 6 | `quantities/position_norm/max` 2.093551841777483e-9 m (arm64 → mac)<br>`quantities/velocity_norm/max` 1.541035970291271e-13 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.22312.11` | 6 | `quantities/position_component/max` 4.656612873077393e-10 m (arm64 → mac)<br>`quantities/velocity_norm/rms` 6.080798886356288e-14 m/s (arm64 → mac)<br>`quantities/position_component/margin` 4.6566128730773926e-5 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.22674.12` | 7 | `quantities/position_component/rms` 3.635038302044006e-10 m (arm64 → mac)<br>`quantities/velocity_norm/max` 6.588303187154146e-14 m/s (arm64 → mac)<br>`quantities/position_component/margin` 2.3283064365386963e-5 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.23177.13` | 6 | `quantities/position_component/max` 5.587935447692871e-9 m (mac → arm64)<br>`quantities/velocity_component/rms` 1.6074221934141944e-13 m/s (arm64 → mac)<br>`quantities/position_component/margin` 5.587935447692871e-4 ratio (mac → arm64) |
| `trajectory/vallado.sgp4/teme.23333.14` | 4 | `quantities/position_norm/rms` 8.811634829008386e-9 m (arm64 → mac)<br>`quantities/velocity_component/rms` 8.78383729968232e-13 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.23599.15` | 4 | `quantities/position_norm/rms` 2.608605793575391e-10 m (mac → arm64)<br>`quantities/velocity_norm/rms` 8.651158073647483e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.24208.16` | 4 | `quantities/position_norm/rms` 1.6424269533369247e-10 m (arm64 → mac)<br>`quantities/velocity_norm/rms` 5.970322634271132e-15 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.25954.17` | 7 | `quantities/position_norm/max` 3.1351474918573535e-9 m (mac → arm64)<br>`quantities/velocity_norm/rms` 1.7939450550335124e-15 m/s (mac → arm64)<br>`quantities/position_component/margin` 1.8189894035458565e-7 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.26900.18` | 0 | 0 |
| `trajectory/vallado.sgp4/teme.26975.19` | 6 | `quantities/position_component/max` 7.450580596923828e-9 m (arm64 → mac)<br>`quantities/velocity_component/rms` 8.591830091370735e-14 m/s (mac → arm64)<br>`quantities/position_component/margin` 7.450580596923828e-4 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.28057.20` | 5 | `quantities/position_norm/max` 5.792528454915151e-10 m (mac → arm64)<br>`quantities/velocity_component/rms` 2.875676490645391e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.28129.21` | 4 | `quantities/position_norm/rms` 5.142495681589469e-10 m (mac → arm64)<br>`quantities/velocity_norm/rms` 1.4478520832303507e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.28350.22` | 3 | `quantities/position_component/rms` 7.209034609976443e-12 m (arm64 → mac)<br>`quantities/velocity_norm/rms` 2.994830971146038e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.28623.23` | 3 | `quantities/position_norm/rms` 5.254092922691298e-12 m (arm64 → mac)<br>`quantities/velocity_component/rms` 1.7362344768755904e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.28626.24` | 2 | `quantities/position_norm/rms` 3.0533064412311545e-15 m (mac → arm64)<br>`quantities/velocity_norm/rms` 2.7894836302486993e-15 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.28872.25` | 4 | `quantities/position_component/max` 5.820766091346741e-11 m (mac → arm64)<br>`quantities/position_component/margin` 5.820766091346741e-6 ratio (mac → arm64) |
| `trajectory/vallado.sgp4/teme.29141.26` | 4 | `quantities/position_component/rms` 4.39919163592231e-11 m (arm64 → mac)<br>`quantities/velocity_component/rms` 4.121220265432165e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.29238.27` | 7 | `quantities/position_component/rms` 1.1270805698302514e-10 m (mac → arm64)<br>`quantities/velocity_component/max` 2.6147972675971687e-12 m/s (arm64 → mac)<br>`quantities/velocity_component/margin` 2.6147972675971687e-6 ratio (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.33333.29` | 7 | `quantities/position_component/rms` 4.721024074356113e-10 m (mac → arm64)<br>`quantities/velocity_component/max` 4.547473508864641e-13 m/s (mac → arm64)<br>`quantities/velocity_component/margin` 4.547473508864641e-7 ratio (mac → arm64) |
| `trajectory/vallado.sgp4/teme.33335.31` | 4 | `quantities/position_norm/rms` 1.4979204477034785e-10 m (mac → arm64)<br>`quantities/velocity_component/rms` 2.2169298037280237e-16 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.4632.1` | 3 | `quantities/position_norm/rms` 1.9446182444568842e-10 m (arm64 → mac)<br>`quantities/velocity_component/rms` 9.945282660794375e-15 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.5.0` | 4 | `quantities/position_component/rms` 5.623667065310457e-10 m (arm64 → mac)<br>`quantities/velocity_norm/rms` 5.769099592085181e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.6251.2` | 5 | `quantities/position_component/rms` 5.037319375844943e-11 m (arm64 → mac)<br>`quantities/velocity_norm/max` 2.7276373226697663e-13 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.8195.3` | 4 | `quantities/position_norm/rms` 1.8984926646929782e-10 m (mac → arm64)<br>`quantities/velocity_norm/rms` 2.604722175760779e-14 m/s (mac → arm64) |
| `trajectory/vallado.sgp4/teme.88888.28` | 3 | `quantities/position_norm/rms` 8.631800165333588e-11 m (arm64 → mac)<br>`quantities/velocity_component/rms` 7.629180450244717e-14 m/s (arm64 → mac) |
| `trajectory/vallado.sgp4/teme.9880.4` | 6 | `quantities/position_component/max` 6.984919309616089e-10 m (mac → arm64)<br>`quantities/velocity_norm/rms` 5.6392040191293e-14 m/s (arm64 → mac)<br>`quantities/position_component/margin` 6.984919309616089e-5 ratio (mac → arm64) |
| `trajectory/vallado.sgp4/teme.9998.5` | 4 | `quantities/position_norm/rms` 8.338724754219164e-10 m (arm64 → mac)<br>`quantities/velocity_component/rms` 8.753280775633743e-14 m/s (arm64 → mac) |

## Applying the comparisons

**Time partitions.** Keep motion commands on their relative clock. A positive
cruise of one binary64 step near 5 s can collapse to a single instant when added
to a mission epoch near 820 million seconds. Such a command occupies no resource
interval. Compare adjacent mission epochs exactly and check pose continuity
across the instant. A tolerance on all joins would also hide real gaps.

**Replay identity.** Compare complete serial and parallel reports on the same
build. A content digest still binds an artifact to its exact inputs, including
asset order. A fixed digest from a different math build cannot distinguish a
last-bit geometry difference from a scheduling change. Keep independent checks
of discrete outcomes and work charges.

**Encounter fits.** The [reference parabola fit](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Utils/TimeParabolaFit.m#L60-L95)
selects the three lowest objective values, expanding only on rank loss. In one
full-rank encounter the two closest times differ by 2.275 microseconds. On Linux
arm64 the fitted width differed from the independent reference by 0.0231%.
For that case the [usage test](../packages/orbital_conjunction/test/pc3d_test.exs)
checks width separately through the unsaturated duration fraction, then removes
its common factor from the proxy and log ratio. The violation flags, refinement
level and absolute indicator checks still apply.

**Loopback workers.** A VM that starts distribution dynamically needs a running
port mapper. The integration test starts it on loopback before starting the node,
so a clean runner does not need a previous distributed session.
