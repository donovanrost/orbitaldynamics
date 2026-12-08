# P5k feedback event tail helper
Status: DONE. `tools/gate orbital_artifact` PASS (117 steps); orbital_replanning_evidence 156 passed; orbital_replanning ORBREPL_RESULT; `tools/oracle check` identical to integration (399 files, 32 jobs, 0 errors).
## What changed
- `PressureSupport.operational_feedback_event/4`: event derived from an operational-feedback override (type, `operational_feedback.<field>` source, scope, window, trust boundary, nils dropped). Seven `*_feedback_events` modules converted whole (activity success command+maneuver merged into one kind table; station throughput+contact likewise).
- `PressureSupport.review_feedback_tail/4`: source, scope, operator-review trust boundary, optional `reasons:` / `key:` (a key not given stays absent, so uncompacted timeline-diff events keep their exact key set).
- New `ReviewFeedbackEvents` (136 lines): contact, station-throughput, observation and maneuver-uncertainty events shared by realized feedback, operational timeline and maneuver review. `RealizedFeedbackPressureEvents` and `OperationalTimelinePressureEvents` converted whole.
- `TimelineDiffFields.changed_event_context/1`, `removed_event_context/1`, applied by `refactor/scripts/P5k/convert_timeline_diff_tails.py` to the command, downlink, maneuver, removed, contact, observation (events, identity), resource, contact/command identity, link quality and latency (tail only) builders and the application-pressure event.
- Tails also converted in `TimelinePressureBranches` (4 events), `CommandWindowOperationalFeedback`, `ManeuverReviewOperationalFeedback`.
- Not converted (DEC-P5k-1): objective_satisfaction / score_term / objective_tradeoff / station_calendar / recommendation pressure builders (different tail with objective fields), collection latency's context block.
## Lines (lib, wc -l, before -> after)
- orbital_replanning_evidence total: 40,710 -> 40,358 (-352; includes new ReviewFeedbackEvents 136, PressureSupport +49, TimelineDiffFields +33)
- activity_success 164->88, station 115->69, target_priority 59->44, downlink_demand 113->110, maneuver_uncertainty 119->114, observation 292->294, spacecraft_resource 306->299
- realized_feedback_pressure_events 299->223, operational_timeline_pressure_events 313->244
- timeline_diff: command 108->96, downlink 369->357, maneuver 229->199, removed 363->350, resource_events 814->760, contact_command_identity 316->290, latency 418->421, contact/feedback 116->104, link_quality 499->487, observation/events 452->381, observation/identity 377->351, pressure_events 262->267
- timeline_pressure_branches 431->439, command_window 265->266, maneuver_review 228->204
- No new file over 800 lines; resource_events fell from 814 to 760.
## Proof
- `snapshot_tail.exs`: seeded fuzz (2,500 calls per function, args stored and replayed) of every public function of all converted modules; 0 mismatched calls after each batch (base snapshot taken before the batch).
- `compare_old_new.exs` (old source from git 309e2d77b vs new, 8,000 dense rows per function): 0 mismatches for all 21 modules, 7k to 60k non-empty results each (collection latency: 0 non-empty here; covered by the snapshot, 140 non-empty).
## Decisions logged
DEC-P5k-1.
## Follow-ups
- The objective/score-term/tradeoff/station-calendar/recommendation pressure builders carry a different tail (objective_status fields, `ObjectiveSatisfactionMetrics.trust_boundary`); a second helper could cover them.
- `TimelineDiffFields.trust_boundary/1` and `TimelinePressureBranches.operator_review_trust_boundary/1` duplicate `PressureSupport.operator_review_trust_boundary/1`.
