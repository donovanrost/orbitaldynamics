# Should a disconnected observation start now?

**Host-only shadow research.** One spacecraft, one authorized `observe`, one payload
and target, one decision at a time. A shadow execute means the hypothetical
collection fits now. A defer permits a fresh assessment up to a deadline.
An inhibit rejects this attempt. None grants authority, queues work or
triggers another assessment.

[Activity](../../orbital_activity/README.md) supplies a target, source window,
pointing fields and payload preconditions. A collection spends energy and
fills the recorder, so a missed earlier contact can change the answer.
[ResourceStateTrace](../lib/orbital/resources/resource_state_trace.ex) models
both effects at collection end. A health check lacks this combination.
Contacts involve shared station commitments, commands require operational
authority, and burns, slews and tracking need separate guidance or control
evidence. A wrong execute could spend scarce resources. This model says
nothing about reversibility, continuous power, thermal safety or image quality.

The [downstream operations layer](../../../docs/feature_set/product_thesis.md)
owns workflow, approval, command/contact execution and durable audit. Keep
planning, shared reservations and campaign optimization on the ground under
Elixir/OTP. A recommendation is evidence only. Never accept it as an input,
command, uplink, schedule or event-action request. No execution, selection,
repair, reservation writes or scheduling. The [activation gate](../../../docs/feature_set/v4_activation_gate_decision.md)
stands. This study adds no API, published schema, capability or flight claim.

## Frozen research profile

Use the following logical records for replay. All time tags are unsigned
64-bit nanoseconds from one scenario epoch on a continuous clock. All
quantities are unsigned 64-bit integers unless stated. Use mWh, decimal
bytes (one MB = 1,000,000 B) and microdegrees. Compare exactly. At a ground
boundary interpret a finite binary64 value as its exact rational, scale in
integer arithmetic, then floor availability, capacities and lower bounds,
ceil upper bounds, demands and reserves. Round time windows inward and
uncertainty outward. Reject invalid ranges and overflow. Multiplication in
binary64 before rounding can erase the last fraction. Fixtures start in
integer units and never round-trip through the ground trace.

* A simulated issuer binds exactly one single-use grant to spacecraft,
  activity, type, payload, target, grant id, increasing per-spacecraft
  sequence and content digest. Bind issuance, authority [not_before,
  not_after), collection window [start, end), positive duration d,
  post-collection battery and free-space reserves, upper energy and data
  demands covering the entire collection, age limits by channel, maximum
  clock width, inclusive pointing knowledge ceiling, strict tracking ceiling
  and maximum drain and fill per second.
  Pin profile and grant revision 1, the parameter revision and digest,
  and `tier_1_declared_activity_resource_state_trace` from
  `resource_state_trace.v1`. Require issuance ≤ not_before ≤ start.
* The pinned table supplies positive capacities, reserve floors, age,
  clock and pointing ceilings and conservative drift rates. Take larger
  reserves and rates, smaller ceilings. No positive credit for generation,
  removal or an unconfirmed downlink. Require explicit applied effects,
  including both zeros. Ground planning can default omitted effects to zero.
* A caller supplies a closed clock interval [lo, hi] and one optional sample
  per channel. Each has validity, sample and arrival tags with
  sample ≤ arrival ≤ lo. Numeric samples enclose battery remaining,
  recorder used and pointing knowledge error. The pointing upper bound
  must cover the decision instant including drift. The same sample carries
  estimate-to-reference separation e, knowledge uncertainty k at least as
  large as the sample error, true relative speed bound W (µdeg/s) and
  speed growth bound A (µdeg/s²). Require reference coverage and valid
  bounds from sample s through hi + d. Mark pointing unknown otherwise. Discrete samples carry
  mode, payload availability, lifecycle status and approval together,
  revocation floor, observe suppression and remaining timeline preconditions.
  Require discrete facts valid through hi or mark unknown. Ground
  [preconditions](../../orbital_activity/lib/orbital/activity/precondition_summary.ex)
  can be clear for absent flags. Require explicit completeness separately.
* Require a simulated issuer commitment that the supplied revocation floor
  and suppression bit remain complete through an **exclusive** horizon H.
  This lease excludes unseen changes before H. A recent packet alone cannot
  establish that. A missing lease gives H = 0. This is an assumption for
  replay, with no network or claim of immediate disconnected revocation.
* One simulated ledger slot binds grant id, sequence and digest to a consumed
  bit and generation checked against an independent trusted high-water mark.
  Provision once for the scenario. No eviction, replacement or wrap.

Bound preparation before decoding variable data. Allow one of each record,
one bit for suppression, fixed enumerations, at most 16 bytes per opaque id
and 32 per digest. Reject excess counts or lengths without scanning tails.
Two grants inside one delivery exceed capacity and conflict. An identical
redelivery is a separate call. Use checked arithmetic, wide intermediates
for rate products and signed post-demand differences for shortfalls.
Underflow of a physical lower bound clips at zero. Never wrap a timestamp.

## Decision and reason order

The following lists define bit order from low to high, first listed reason
primary. Retain all applicable bits in the evaluated stage. Admission
failures end evaluation before state checks. On unsafe framing report only
`capacity_exceeded` (also `authorization_conflict` for multiple grants).
Otherwise check independent admission facts, skipping operands unavailable
because of a prior failure. Never clear a failed integrity check by deleting
a malformed value. Preserve the failure on the delivery.

1. **Admission inhibits**, in order. `capacity_exceeded` covers size limits.
   `input_malformed` covers failed integrity, invalid domains, inverted
   intervals, impossible timestamps or arithmetic failure. `version_mismatch`
   covers any pin mismatch. `authority_missing` covers zero grants.
   `authorization_conflict` covers inconsistent identity or slot binding.
   `ledger_unknown` covers absent, unverifiable, torn or rolled-back history.
   `constraint_conflict` covers an empty window intersection, insufficient
   duration available or either reserve plus demand above capacity. Test
   feasibility before subtracting d.
2. **State inhibits**, in order. `already_recommended` for consumed,
   `clock_unknown` for absent time or hi − lo above ceiling,
   `authority_revoked` for sequence ≤ floor, `authority_expired` for
   hi ≥ not_after, `lease_lapsed` for hi ≥ H, `too_late` for
   hi > latest_start, where latest_start = min(end, not_after) − d.
   `discrete_unknown` for any missing, invalid-quality or stale discrete
   channel, `not_approved` unless both lifecycle fields are approved,
   `mode_not_nominal` for any other mode, `payload_unavailable` for false,
   `activity_suppressed` for true, `precondition_blocked` and
   `review_required` for the respective remaining timeline conditions,
   including degraded for review. A protected auto-approvable row is
   insufficient. Evaluate known channels independently. For absent time
   report only consumed if applicable and clock_unknown. For excessive
   width still use the supplied interval.
3. **Defers**, in order. `window_not_open` for lo < start.
   `battery_unknown`, `recorder_unknown`, `pointing_unknown` for missing,
   invalid-quality or stale numeric channels. For every channel age is
   hi − sample, fresh through its limit inclusive. Skip value checks for
   unknown channels and record which channels failed. For fresh values
   compute drain and fill as ceil(rate × age / 1,000,000,000).
   `battery_shortfall` if max(0, battery low − drain) − energy < battery
   reserve. `recorder_shortfall` if capacity − min(capacity, used high +
   fill) − data < free reserve. `pointing_insufficient` if pointing high
   exceeds the knowledge ceiling. Equality passes there.
   Finally defer with `tracking_insufficient` if the continuous tracking
   envelope reaches or exceeds the grant ceiling. **Equality fails** for
   this predicate. Return reevaluate_not_after =
   latest_start only for defer. At that instant a new assessment must still
   pass every check. One ns later it inhibits even if telemetry recovers.
4. **Execute** with `ready` alone if all checks pass. The half-open
   collection may end exactly at expiry.

Model a pure transition returning the proposed slot with consumed set and
generation incremented only on execute. The harness must serialize attempts,
verify and atomically commit that transition before exposing execute.
A failed or ambiguous commit suppresses the result with ledger_unknown and
quarantines the slot. Restart requires verified continuity including time,
lease and generation. Offline replay restores the identical prior. A live
duplicate sees consumed even with a new sample. A defer survives no deadline
extension and changes no slot. This models no operational effect.

Preserve original inputs and provenance, all version and digest pins,
scenario, delivery and sample identities, build, interval, ages, effective
limits, worst post-state and deltas, latest start, ordered reasons, result,
deadline and both slot images. Mark unevaluated fields unavailable. Keep
truth, ground rows, violations, manual gates and first mismatch separately
on the ground. Retain full inputs there even when a bounded result carries
only references.

## Tracking through collection

Separate knowledge from performance as in the [control performance
guidance](https://ecss.nl/wp-content/uploads/2017/11/ECSS-Training-L2-E60-Control-engineering-Control-Performance-%282017-11%29.pdf).
An accurate estimate can describe a spacecraft pointing far off target.
At s the true rotation distance to the reference is at most e + k by the
triangle inequality. Subsequent distance increases by at most the integrated
relative speed. Bound that speed at elapsed time u by W + Au in SI time.
For T = hi − s + d in ns, the latest possible end gives the largest bound
over every possible start and every instant of collection, including gaps
between samples. In microdegrees use

    E = e + k + ceil(W T / 10⁹) + ceil(A T² / (2 × 10¹⁸))

Require E below the ceiling. Overflow fails this check. The [recorded
hold](../../orbital_bench/dev/observation.md#tracking-evidence) derives
the evidence before collection. The ground gate instead compares the true
supremum directly. In the excursion witness, alternate 49,900 ± 800t(1−t)
on successive seconds with local t in [0,1]. Velocity is continuous.
Every integer sample passes 50,000 while the first midpoint reaches 50,100.

## Why losing information cannot help

Order inhibit < defer < execute. Fix an admitted envelope including grant,
table, delivery, integrity evidence and prior slot. Widen numeric intervals,
move sample times earlier, enlarge the clock interval, reduce H, increase
the pointing upper bound or replace known channels with unknown. Never
restore known data in this order. Compare admitted views only. Admission
failures remain latched outside the order.

Each check caps permission. Increasing hi or decreasing lo can only worsen
age, clock width and window containment. A smaller H can only lose lease
coverage. Larger age increases or preserves rounded drift, reducing the
battery lower bound and free-space lower bound. Larger e, k, W, A or T cannot decrease E.
Every term is nonnegative and ceiling division is monotone. Increasing
these inputs cannot recover from overflow. A larger knowledge bound
cannot restore a pass. Unknown numerics cap at defer, the worst numeric
outcome. Unknown discrete facts or clock cap at inhibit. Thus even if
a specific reason disappears, its replacement cannot raise permission.
The minimum of these caps preserves the order. Reason priority breaks ties
only. This proves a single-decision property, never an ordering of histories
after different consumes.

If true current state lies within the drift-expanded bounds, discrete
assertions hold, time is enclosed and the issuer and ledger hypotheses
hold, every shadow pass also passes the corresponding complete check.
A defer cannot hide a true inhibit under these assumptions. Freshness alone
proves none of them.

## Comparison and decision criteria

Freeze hand-derived reasons and outcomes before running ground comparisons.
On complete truth use `Activity.observe!/5`, lifecycle vocabularies and
`Activity.precondition_summary/1`. Require approved status and approval,
and inhibit on blocked or review. Apply a single hypothetical fixed-duration
row with `ResourceStateTrace.trace/3`. Defer on any violation or reserve
shortfall using unconstrained evidence before saturation. Compare the
trace against exact integer balances within 0.001 mWh and 0.001 B absolute,
well below one fixture unit (whole Wh and MB demands and capacities,
states ≤ 100 Wh and 100 MB, fewer than ten binary64 operations at these
scales). Round the checked balances to nearest fixture unit for comparison.
Take the minimum with independent hand gates for timing, authority, ledger,
mode, knowledge and other facts without a ground oracle. Never derive
shadow labels from that projection. Require agreement or a more conservative
shadow with an identified information gap. Any more permissive result fails.

Recommend a separately reviewed host-only prototype only if all categories,
adjacent threshold values, reasons and precedence are covered, all ground
projections match, no permissive case occurs, widening pairs are structurally
valid and ordered, laundering is rejected, no case remains undecidable and
the production diff is empty. Otherwise revise. No runtime conclusion
follows from checking labels.

Screen a future owner under the [Rust admission checks](../../../docs/rust.md).
Budget ≤32 predicate groups, 1024 B prepared input, 512 B result, 128 B
retained and 2 KiB scratch per call, zero heap and I/O. Require release
scalar p99 ≤10 µs in each of five warmed 100,000-call mixed runs and
≥100 serial ground comparisons/s in each of five 1,000-case runs. Report
hardware, builds, timer overhead, median, maximum, variation and memory.
These are host screening goals only.

## Independent safeguards

Before increasing authority require independent ground recomputation,
a separate reserve monitor with veto and safe fallback, independent power
and fault protection, controlled parameters, verified lease and revocation
delivery, trustworthy time and restart fault injection. Stop on a missed
veto, duplicate effect, unexplained disagreement or exceeded allocation.
Require separate decisions for simulated conditional execution, alternative
selection, local repair and short-horizon scheduling. At each stage replay
faults and prove containment within assigned time, resources and commitments
before considering the next. Distributed comparison on matching local,
standalone and two worker placements and representative target evidence
remain open.

[Space segment operability §5.7.2(i) and §5.7.3](https://ecss.nl/standard/ecss-e-st-70-11c-rev-1-space-segment-operability-15-october-2025/)
motivates parameter visibility and distinguishes execution levels. None
applies here. [Safe restart and prerequisites](https://swehb.nasa.gov/spaces/SWEHBVC/pages/50888966/SWE-134%2B-%2BSafety%2BCritical%2BSoftware%2BDesign%2BRequirements)
and [run-time assurance](https://ntrs.nasa.gov/citations/20200001756)
inform these safeguards without establishing compliance.

## Replay evidence

Run from the repository root.

```sh
tools/test --jobs 1 --only-changed orbital_resources -- test/orbital/resources/shadow_observation_test.exs
```

To read [the cases](../test/fixtures/shadow_observation/cases.json), shallow
merge each named input object over its defaults. Each case is independent
except for the listed sequences. Grant expiry denotes not_after. A single
age limit applies to every channel in these examples. A and P are symbolic
digest references local to the expanded scenario, with table revision 1
expected. A verified slot matches the grant and trusted generation.
The count describes a delivery of the template grant, with count two
representing competing bindings. Other slot labels inject precisely the
indicated verification failure. Integrity false stays latched on deletion.

Exclude the true tracking supremum from the view. Default e, W and A
to zero for an aligned stationary estimate. Start the remaining view from truth with singleton clock and numeric
intervals, H = 150 s, valid samples taken and delivered one second before
truth time. Apply view and sample-tag overrides independently. Arrival
equals sample even after an override. Null denotes unknown. Approval is
[status, approval_status]. Remaining conditions encode spacecraft unavailable
for blocked, degraded for review and otherwise complete clear flags.
An unconfirmed removal is scenario context only. In the missed contact
case 95 MB remain used. Adding 10 MB overflows by 5 MB even though assuming
the planned 30 MB removal would leave 25 MB free.

The first reason is primary. The hand-labelled gate is the complete
ground permission ceiling for facts outside the two package checks.
For instance an expired grant inhibits even with clear preconditions,
while a lapsed local lease alone leaves the fully informed ground case
clear. The trace uses a relative zero start to isolate resource arithmetic
from the separate absolute time gate. Offline restores the original slot,
live redelivers against the committed slot, and the two restart sequences
restore an unconsumed prior after defer.

[Fixture checks](../test/orbital/resources/shadow_observation_test.exs)
originally covered 86 cases. Ground and shadow labels agreed in 57 (18 execute,
9 defer, 30 inhibit). Against ground execute, 13 labels deferred and
16 inhibited. All 29 differences had information gaps. None widened
permission. All 39 declared widening pairs preserved the order. The
malformed and deleted deliveries both inhibited and failed admission to
the widening relation. The suite checks ground facts, reason order and precedence, adjacent
boundaries, feasibility and timing inequalities, and widening structure.
Other labels, including ledger and discrete reasons, remain hand-derived.
The suite cannot establish a future implementation's correctness,
physical containment, real lease delivery or atomic restart.

## Original specification decision

**Go for a separately reviewed host-only prototype.** The catalogue covers
the specified boundaries and every reason, including competing inhibits
and defers. All projections and information-order checks passed. No case
required an unresolved tie and no production code changed. Use these
fixtures as acceptance inputs and add generated widening and restart
fault tests against the first implementation. Stop on any mismatch or
budget failure. Ownership and approval remain open. No evaluator, target
trial, operational change or increase in autonomy is authorized here.

## Host replay decision

**Proceed with simulated shadow replay only.** The resources-owned
[host contract and measurements](shadow_decision_contract.md) passed the
screen. All 100 ordered masks, outcomes, applicable deadlines and proposed
slot changes matched. Two processes returned identical bytes. Recomputing
the independent ground checks gave 66 agreements, 34 conservative differences
and zero permissive differences. All 39 fixture pairs and one million
generated admitted pairs preserved the order (794054 inhibit, 134929 defer
and 71017 execute bases). No generated pair was discarded. Each of nine operators ran
100,000 times plus 100,000 mixed masks. Independently widen each of
e, W and A with probability one half per pair. Bases varied
interval widths, sample freshness, lease coverage and discrete facts.
The changes included shortening discrete validity and losing quality.

The [history tests](../../../crates/orbital_resources_shadow_observation/tests/replay.rs) replayed
the four sequences and 10,000 seeded twelve-attempt histories. No duplicate
consume or exposure occurred. A crash before commit allowed the same
assessment. After commit a retry saw consumption even without exposure.
Failed readback, ambiguity and rollback quarantined the slot. Missing time
or lease inhibited reassessment. This verifies a serialized model only.

Keep the independent safeguards above. The [wheel study](../../orbital_bench/dev/wheel_sensing.md#results-and-decision)
checks containment and placement for one synthetic hold. No authority change, execution or target claim.
