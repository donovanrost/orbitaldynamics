# D3b timeline_diff consolidation
Status: DONE (pending gate/oracle results recorded below)
## What changed
- CP `timeline_diff_*` (69 files, 7.4K lines) plus `TimelineTransitionApplicationPressureEvents` consolidated into 16 files (~5.2K lines):
  `TimelineDiffFields`, `ObservationFields`, `ObservationIdentity`, `ObservationEvents`, `LinkQuality`, `CollectionLatency`, `ResourceEvents`, `ContactCommandIdentity` (new, merged), plus the unchanged-in-shape feedback-event modules, `PressureEvents` and `ReviewRows`.
- Callback injection removed (about 1,700 `callbacks` references): `TimelineDiffPressureEventCallbacks` and every `default_callbacks`/`callback!` deleted; helpers are called directly. `ValueEncoding.{compact_map,stringify_keys,encode_value}` replaced by `Orbital.Artifact.Encoding`.
- 121 pure-delegation functions (facades such as `TimelineDiffObservationLightingFields`) deleted; call sites rewritten.
- `PressureEvents.pressure_events` rewritten with shared tail helpers (three near-identical 40-line chains collapsed).
- Scripts: `refactor/scripts/D3b/{strip_callbacks,merge_modules,fix_aliases}.py`.
## Notes
- `ScalarValues.numeric_or_nil` (keeps integers) differs from `Encoding.numeric_or_nil` (floats), so it was kept.
- `ValueEncoding.put_default_if_present`/`branch_id_fragment` still used (D3c1 deletes ValueEncoding).
