# Refined fleet capacity

The fleet-day target is **6,000 spacecraft, 2,000 distinct illumination sites and a continuous 24-hour planning horizon**. The [constellation designs](fleet_day_designs.md) define the four-shell twilight fleet and six-shell mixed-inclination fleet, including their calibrated J2 states and nested subsets. The short 250-second screening experiments below use their own horizons and controls.

See the [complete fleet days](#complete-fleet-days-at-6000-spacecraft) for measured global scheduling, verification and publication costs.

[Illumination sizing](illumination_sizing.md) compares sampled fleet sizes and mirror areas across seasons before scheduling.

## First booking resource checks

The [thermal network](thermal_network.md#scheduling-cost-and-refusal-evidence)
stress case starts the pack 0.05 K above its operating floor. These synthetic
limits produce frequent refusals. Use the command and admission file under
[continuous service](#continuous-service), replacing the coverage, shell and
handover options with `--demand-seconds 40`. Run both designs. For the network
add `--wheels battery --thermal network` (60 s resource grid). For the separate
detour comparison add only `--keep-out-detours`.

A profiling pass counted distinct transition inputs within each prepared job.
All 26,113 mixed and 126,733 illumination network transitions were distinct,
as were all 12,768 standard illumination transitions. A transition cache
would have had no hits. On empty timelines the sampled path work on network
violations was 152.1 and 1,316.2 s respectively. Extra resource assessments
on path failures took 1.8 and 11.6 s. With existing bookings the comparison
reversed to 13.1 versus 27.2 s and 5.2 versus 25.3 s. This is why the network
itself requests early assessment only on an empty timeline.

The table compares paths first with the new order on an eight-core development
host with four workers. Battery and network rows average two fresh runs per build
in baseline, changed, changed, baseline order. Detours use one pair per
design, changed first on mixed and baseline first on illumination. Times are seconds. Moving and horizon are the
sampled moving stages, replay is sampled resource replay, and memory is the
mean of the child process peak RSS measurements in MiB.

| Design and model | Wall | Moving | Horizon | Replay | Proposals | Assessments | Peak RSS |
|---|---:|---:|---:|---:|---:|---:|---:|
| Mixed battery | 234.3 → 232.1 | 52.7 → 52.6 | 13.5 → 13.8 | 12.4 → 12.4 | 31,229 | 2,655 | 1,738 → 1,557 |
| Illumination battery | 258.6 → 260.7 | 73.5 → 74.4 | 16.1 → 16.5 | 1.6 → 1.6 | 36,707 | 2,683 | 1,635 → 1,666 |
| Mixed network | 431.3 → 267.7 | 144.5 → 48.3 | 45.2 → 14.8 | 50.0 → 50.8 | 45,856 | 9,970 → 10,231 | 1,332 → 1,338 |
| Illumination network | 2,077.5 → 677.2 | 886.7 → 34.2 | 246.3 → 11.0 | 281.2 → 272.0 | 163,208 | 59,564 → 61,201 | 2,320 → 1,669 |
| Mixed detours | 366.8 → 260.3 | 87.1 → 64.5 | 25.1 → 15.1 | 24.8 → 23.5 | 11,396 | 3,205 | 6,066 → 1,953 |
| Illumination detours | 354.6 → 275.6 | 102.0 → 80.5 | 23.7 → 17.7 | 18.4 → 17.3 | 11,496 | 3,290 | 5,032 → 2,340 |

The network refused 7,454 of 7,529 early assessments on the mixed day
and 59,267 of 59,432 on the illumination day. Timing counters
`early_resource_assessments` and `early_resource_refusals` count these calls
and refusals. Proposal counts and bookings stayed fixed.

All 209,064 network trials agreed on start, duration and acceptance.
When both checks failed, the resource reason replaced the sampled path
reason on 243 mixed and 1,505 illumination trials. The published decisions
retained 30 and 35 of these changes. No unknown changed to infeasible.
Final planning evidence matched apart from attitude, resource and path
evaluation counts. All eight digests matched on battery and detour days.

Detours keep 33.75 MiB of position cells live in these runs. The site
scheduler adds the size of the bound cells to its temporary binary heap
threshold so that those inputs leave room for transient batches. In a
separate mixed detour trace, major collections fell from 1,590 to 259 and
total collection time fell from 122.0 to 40.5 s. The worker restores the
previous threshold on exit.

## Circuit battery screening

In compact fleet proposals with route screens enabled, each model can
request an order through the optional `screen_order(session, modes)`
callback at preparation. The widest request applies to the asset's full
set of resources. The order is fixed for that preparation.

| Model request | Empty timeline | Append | Insertion before a booking |
|---|---|---|---|
| Circuit with peak load above initial capability (`:append`) | Resources first | Resources first | Paths first |
| Thermal network (`:first_booking`) | Resources first | Paths first | Paths first |
| Other circuits, energy storage and default (`:after_paths`) | Paths first | Paths first | Paths first |

For a [circuit](battery_equivalent_circuit.md), compare the largest mode
load plus the largest phase load with bus power available at the initial
SOC, polarization and temperature, including converter loss. A linked
pack uses its node's initial temperature. This sizing heuristic ignores
generation and whether both maxima coincide. Equality or unavailable
inputs leave paths first. A pack with sufficient initial power may still
fail later on reserve, temperature or voltage. Only replay decides that.
The heuristic never rejects work. A global generation ceiling cannot
prove a shortfall here. The array alone allows up to
1361 × 2 × 0.3 × 0.9 = 734.94 W, above the combined 700 W peak.

Early assessment follows timing, the arc probe, tracking and successor fit.
It uses the actual proposed timeline including the terminal maneuver.
A decisive resource violation skips sampled paths and their evidence.
It takes precedence even if a path would fail or return unknown, so an
attempt can change from unknown to infeasible. A resource unknown still
runs paths and yields to a path failure. On path failure, speculative
resource state is discarded and work remains charged. Tight budgets can
therefore exhaust at different points. Verified route replay and final
verification retain their original checks.

For the 64-spacecraft days above, add `--wheels battery --circuit` for a
60 s resource grid, plus `--thermal network` for the paired day or
`--circuit-parallel 6` for the larger pack. In a separate profile, replay
also ran on path failures without committing the result. The table counts
path time on all resource violations and extra replay time on path failures.
A simultaneous failure contributes to both columns.

| Day and placement | Trials reaching checks | Avoidable paths (s) | Extra replay (s) |
|---|---:|---:|---:|
| Mixed 7s4p, empty | 2,003 | 44.44 | 0.55 |
| Mixed 7s4p, append | 18,096 | 332.64 | 15.28 |
| Illumination 7s4p, empty | 1,250 | 23.70 | 1.50 |
| Illumination 7s4p, append | 23,828 | 527.21 | 17.03 |
| Mixed paired 7s4p, append | 15,896 | 275.48 | 24.76 |
| Mixed network with energy storage, append | 6,373 | 12.15 | 27.20 |
| Illumination network with energy storage, append | 4,932 | 4.38 | 23.49 |
| Mixed 7s6p, append | 5,735 | 0 | 14.91 |

No insertion reached these checks. Choosing the best order separately
for each spacecraft in hindsight would have saved at most another 4.36 s
on any day. The 7s6p pack had no violations. Checking every circuit early
increased its mean wall time from 178.6 to 194.1 s across four runs per
build, which motivated the sizing rule.

The following production runs compare the original network-only order
with the sizing rule. Each row averages two runs per build in baseline,
changed, changed, baseline order on an eight-core M1 Pro with four workers.
Moving, horizon and replay are sampled verification stage seconds. They
can overlap other stage counters. Assessments include early and late work.

| Design and model | Wall (s) | Moving (s) | Horizon (s) | Replay (s) | Assessments | Early refusals after |
|---|---:|---:|---:|---:|---:|---:|
| Mixed 7s4p | 618.2 → 223.0 | 231.8 → 29.1 | 67.2 → 6.7 | 17.4 → 19.8 | 16,258 → 20,099 | 17,578 |
| Illumination 7s4p | 900.9 → 326.1 | 384.6 → 45.6 | 96.3 → 9.1 | 23.0 → 25.1 | 21,381 → 25,078 | 21,920 |
| Mixed paired 7s4p | 622.0 → 337.5 | 163.7 → 30.2 | 52.5 → 7.0 | 97.8 → 106.0 | 22,123 → 25,642 | 23,319 |
| Mixed 7s6p | 182.1 → 181.8 | 48.5 → 49.3 | 13.1 → 13.1 | 2.5 → 2.5 | 2,329 → 2,329 | 0 |
| Mixed network | 270.0 → 270.2 | 48.8 → 49.1 | 14.2 → 14.4 | 51.3 → 50.9 | 10,231 → 10,231 | 7,454 |
| Illumination network | 676.5 → 677.5 | 35.0 → 34.6 | 11.0 → 11.1 | 271.6 → 272.6 | 61,201 → 61,201 | 59,267 |

The default energy days took 232.6 → 228.9 s mixed and 255.7 → 252.7 s
illumination. Detours took 261.0 → 263.1 s and 270.9 → 275.3 s in one
pair each, changed first on mixed and baseline first on illumination.
All eight digests matched for these controls, the 7s6p pack and the two
network days with energy storage.

Independent traces agreed on acceptance, start and duration across
438,899 attempts on the three 7s4p and two network stress days. Resource
violations replaced simultaneous path violations on 3,037 mixed, 2,660
illumination and 2,843 paired attempts. Published decisions retained 501,
122 and 483 of these changes respectively. No unknown became infeasible.
Other changed refusals omitted sampled path evidence. Final schedules and
asset verdicts matched. Decoded planning evidence differed only in the
attitude, path and resource evaluation counts.

## Continuous service

Both fleet drivers take `--coverage-target 0.002 --coverage-interval dusk:0:3600`
to hold a region mean of 0.002 W/m² for one hour from local civil dusk.
Use `dawn:-3600:3600` for the hour before dawn. Omit the interval to
alternate dusk on even site indices with dawn on odd ones. Use one request
per site and omit `--demand-seconds` and `--site-target`. The
[interval, shadow and handover definitions](reference_missions.md#continuous-illumination)
also cover absolute intervals through the reference API.

For a production day, set the paths to the three compiled native libraries,
an admission JSON file and a fresh report directory. From the repository root run

```sh
MIX_ENV=prod python3 packages/orbital_bench/dev/timed_refined_fleet.py 64 \
  --sites 2000 --design illumination --coverage-target 0.002 \
  --shell-radius-km 7100.0 --handover-overlap-s 2 \
  --time-blocks --certified-interiors --anchor-step-s 30 --coarse-scan-s 30 \
  --verification-budget 40000000000 --timeout-s 5400 --admission "$ADMISSION" \
  --illumination-nif "$ILLUMINATION" --prepare-nif "$J2" --platform-nif "$PLATFORM" \
  --report-stream "$REPORT" --partitioned-report --publication-only
```

The example uses the defaults for shell and overlap. The measured admission
file was

```json
{
  "workers": 4, "mission_work": 18000000000, "spacecraft_work": 3000000,
  "batch_work": 3000000, "result_bytes": 33554432, "retained_bytes": 2147483648,
  "spool_bytes": 536870912, "opportunity_spool_bytes": 8589934592,
  "replay_evaluations": 40000000000, "output_bytes": 4294967296
}
```

The custom coverage default allows an unbounded single gap and total shortfall up to the
effective duration. Even a site with no light can meet those budgets.
Use the fractions and covered seconds to assess best effort.
Add `--max-gap-s 0 --max-shortfall-s 0 --coverage-screen` for strict
screening. The screen first tests the union of aligned windows. For sites
that survive, it sums all distinct available beams at each step, ignoring
competition, acquisition, resources and overlap. Failure proves the gap
budgets impossible within the discovered windows. Discovery already
applies elevation, incidence, tracking and operational filters. Passing
this test offers no guarantee of a feasible plan. By default every site
enters the search for partial service.

The coverage drivers set the opportunity search entry and exit margins
to zero. A 0.5 s trim would discard the first point on an aligned 1 s
grid. The five-second standby entry and exit times, slew, settling and
tracking acquisition remain in force. Trials and final refined replay
check physical eligibility at the endpoints and interior seconds. The
quota drivers keep their own margins.

### Relay search and cost

A priority queue keeps one frontier per site, ordered by actual start
time, then descending priority and site ID. The search checks rising
contributions between window arrivals and looks ahead by the requested
overlap at a departure. It never inserts a booking before an already
processed start. At a deficit, rank candidates by sustained combined
reach, then contribution at the first failing step and asset ID. Try
the remaining pass, clipped to the component. On refusal try the minimum
booking rounded up to the grid if shorter. Substitute other members as
needed. Commit the group atomically or roll back its bookings and resource
changes while retaining work counts. Attempted passes retire. Long
bookings can occupy an asset after its contribution ceases to be needed.
Surplus beam-seconds measure this cost one removable member at a time.

For S sites a queue operation costs O(log S). Each activated pass needs
one batched contribution curve with space proportional to its sampled
length. The planner drops expired candidates and keeps selected curves
until that site's result is measured. Screening can visit every step
against every discovered pass for a site. Ranking can rescan a candidate's
remaining seconds against all current members at each substitution.
The physical trial count is bounded by twice the number of eligible
pass components. Each trial can replay a growing spacecraft history.
There is no backtracking or global optimum guarantee.

### Physical trial reuse and collection cost

On the 64-spacecraft days the same search now schedules continuous service
in **17.4 minutes for illumination and 10.1 minutes for mixed**. These
measurements supersede the historical timing tables below. Use the
[continuous service command](#continuous-service) with the admission file
above and a fresh report directory for each run. For quota replace the
coverage, shell and overlap options with `--site-target 0.002 --demand-seconds 40`.
Use `mixed` for the second design and replace 64 with 16 for the pilots.

On an eight-core ARM64 host with OTP 29.0.5 and Elixir 1.20.4, one production
job ran at a time with four workers. Each cell shows before → after.
The 64-spacecraft coverage days ran in baseline, revised, revised, baseline
order for each design. Their times are means and RSS is the higher peak
of each pair. One revised illumination run also traced collections. Quota
reversed design order between versions at 64. The other figures are single
runs. The physical timer is inside scheduling. Wall includes publication
and excludes the independent audit.

| Demand | Design | Assets | Wall s | Scheduling s | Physical s | Peak child RSS MiB |
|---|---|---:|---:|---:|---:|---:|
| Coverage | Illumination | 16 | 399.4 → 217.3 | 388.0 → 203.8 | 335.7 → 173.3 | 2,654 → 2,091 |
| Coverage | Mixed | 16 | 260.7 → 156.9 | 251.4 → 148.5 | 201.1 → 113.5 | 1,330 → 1,852 |
| Coverage | Illumination | 64 | 3,203.3 → 1,076.7 | 3,163.7 → 1,043.8 | 2,841.5 → 874.4 | 5,844 → 6,524 |
| Coverage | Mixed | 64 | 1,513.0 → 628.0 | 1,488.9 → 603.4 | 1,239.6 → 448.9 | 4,776 → 4,399 |
| Quota | Illumination | 16 | 79.1 → 40.2 | 74.9 → 35.9 | 62.5 → 26.4 | 525 → 636 |
| Quota | Mixed | 16 | 83.1 → 46.2 | 79.5 → 42.6 | 67.0 → 33.4 | 516 → 679 |
| Quota | Illumination | 64 | 508.4 → 238.9 | 495.7 → 226.4 | 404.9 → 169.5 | 1,351 → 1,696 |
| Quota | Mixed | 64 | 269.8 → 159.1 | 261.3 → 150.5 | 213.6 → 106.2 | 1,261 → 1,106 |

**Where the time went.** In separate traced 16-spacecraft illumination
coverage runs, scheduling took 375.1 s initially, 234.0 s with only a
16 MiB minimum virtual binary heap, and 207.5 s with local battery reuse
also enabled. All three published identical streams. The collection setting
accounted for most of the gain in these 16-spacecraft traces. At 64 the
stage times include collection pauses, and the separate contributions of
collection and reuse were not measured. Off-heap binaries had triggered repeated
full sweeps of the growing search process. Major collections fell from
1,487 to 83 with the higher threshold. It controls collection frequency,
reserves no memory up front and is restored when the search exits.
The tradeoff is higher peak RSS in some runs.

The screened search uses a 16 MiB floor for relay and 4 MiB for quota.
In the 64-spacecraft illumination relay trace the median old binary heap
at major collections was 7.1 MiB. At 16 spacecraft, a 4 MiB relay control
took 216.2 s and 2,051 MiB, against 203.8 s and 2,091 MiB at 16 MiB.
In contrast, the 64-spacecraft illumination quota comparison at 4 and
16 MiB took 227.5 and 211.5 s with peaks of 1,370 and 2,571 MiB.
The smaller quota setting kept most of the gain with much less memory.
The table reports fresh quota runs with the selected setting.

Battery labels already hit on 2,475 of 2,541 lookups in the original
illumination pilot. Three hits reused a shorter prefix. The 66 misses
had no saved label, including 15 with no predecessor. Serializing the
prefix for comparison took 42.6 s alone. A motion segment references
its complete phase list, so serialization duplicates shared data. The
planner now compares the exact local terms, excluding callbacks. A phase
clock locates a transfer, then the full motion identity, mode, cadences
and boundary grid must match. Each spacecraft keeps its committed
checkpoint through the last sampled activity. Inserting a different
prefix forces replay and rolling back a group restores the old labels.
The independent replay receives none of these tables.

| Coverage | Assets | Attempts / refused | Acquisition checks before → after | Incoming paths reused | Transfer refinement s | Sampled replay s |
|---|---:|---:|---:|---:|---:|---:|
| Illumination | 16 | 4,870 / 3,881 | 4,870 → 2,536 | 1,018 | 54.8 → 12.5 | 78.3 → 34.4 |
| Mixed | 16 | 6,537 / 5,787 | 6,537 → 3,316 | 857 | 27.4 → 8.7 | 37.9 → 15.3 |
| Illumination | 64 | 24,512 / 19,446 | 24,512 → 12,744 | 5,019 | 744.7 → 63.3 | 712.6 → 144.8 |
| Mixed | 64 | 21,350 / 18,372 | 21,333 → 10,973 | 2,943 | 285.6 → 35.1 | 287.9 → 58.0 |

The search still counts each attempted booking and refusal. Quota has
no immediate retry and kept 5,272 / 7,306 attempts at 16 and 30,088 /
15,704 at 64 for illumination / mixed. A shorter relay retry samples
both endpoints again and checks the new conflicts and return. It reuses
acquisition only for the same source and entry sample, and incoming path
evidence only for the same motion plan after tracking succeeds. The
existing timing and probe gate took just 8.5 s across the earlier
64-spacecraft illumination day. A separate slew approximation would
duplicate that cheap check. Seventeen mixed attempts at 64 never reached
acquisition.

**Identity checks.** All schedules, complete decisions, site records,
credits and independently checked verdicts matched. Quota stream hashes
matched. In the decompressed coverage streams the only changed data field
was `attitude_planning.path_constraints.rule_evaluation_count`, which
also changes the physical and stream hashes. Skipping repeated checks
reduces callbacks and can shift later cache evictions. At 64 this count
fell from 77,086,370 to 76,874,969 for illumination and from 59,831,593
to 59,716,918 for mixed. The two runs of each version matched exactly.
One and four workers produced identical streams on 80-site, 16-spacecraft
illumination coverage and mixed quota controls.

### Matched memory pilot

Two 16-spacecraft illumination runs used all 2,000 sites, the same 0.002 W/m²
target and the original 0.5 s numerical trims. Both made 4,882 physical
trials with 3,895 refusals, booked 768 passes for 47,507 beam-seconds and
credited 25,670 s. The schedule, decisions, physical evidence and asset
verdict hashes matched. The tracking cache now stores the validated
eligibility boolean consumed by its only reader. Its keys, validation,
failure paths and stored attitude samples are unchanged. The resource
replay partition fell from 614,636,937 to 115,282,917 serialized bytes.
Separately, activating curves per pass instead of per site reduced peak
curve storage from 3,563,136 to 867,728 bytes. The site report and
activities used 5,705,783 and 17,655,914 serialized bytes respectively.
Peak child RSS fell from 4,065 to 1,753 MiB. These are combined changes,
with some concurrent compilation and focused testing during the pilots.
The timing difference cannot be attributed to either change alone.

| Pilot | Wall s | Schedule s | Curves s | Physical trials s |
|---|---:|---:|---:|---:|
| Initial | 610.996 | 601.990 | 97.622 | 480.675 |
| Compact | 379.541 | 369.795 | 32.202 | 321.993 |

### Continuous fleet days

The 64-spacecraft illumination design delivered **76,048 s across 566 sites**.
The mixed design reached **871 sites with 67,804 s**. Neither supplied a
whole effective interval with all required overlaps at any site.
Illumination spent more time on fewer sites and used more surplus
beam-seconds. Physical verification of candidate bookings dominated both
runs. These measurements describe the greedy planner on this day. They
do not bound the service achievable by another schedule.

All runs used the alternating rule, 20 s minimum bookings and the same
native backends and M1 Pro as the quota study below. Wall includes startup
and publication. The post-run audit in a separate VM reads the published
report, checks support on every booked asset and recounts lit steps from
the emitted sums. The independent chord checker also accepted the first
published report of each design and the strict report. The order was
illumination, mixed, mixed, illumination. Times are individual observations
in seconds. Brief tests and report checks overlapped parts of the series.
The curve column includes building the screen's curves. Screen time covers
the two rejection tests alone. Peak curve memory estimates the flat size
of live sampled tuples, excluding pass metadata and allocator overhead.

| Design | Wall | Schedule | Curves | Physical trials | Screen | Curve MiB | Peak RSS MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| Illumination | 3267.245 | 3232.411 | 243.947 | 2907.024 | — | 3.17 | 4796 |
| Mixed | 1511.731 | 1484.831 | 174.450 | 1234.525 | — | 1.31 | 4247 |
| Mixed | 1503.114 | 1477.333 | 160.305 | 1249.991 | — | 1.31 | 4510 |
| Illumination | 3289.688 | 3254.919 | 236.037 | 2934.911 | — | 3.17 | 5262 |
| Illumination strict | 58.472 | 44.603 | 25.411 | 11.768 | 1.051 | 0.76 | 975 |

| Design | Trials | Refusals | Trials per covered s | Rolled back sets | Bookings | Length p50 / p90 / max (s) | Beam s | Surplus beam s |
|---|---:|---:|---:|---:|---:|---|---:|---:|
| Illumination | 24512 | 19446 | 0.322 | 1564 | 3071 | 20 / 164 / 448 | 164076 | 19183 |
| Mixed | 21350 | 18372 | 0.315 | 696 | 2202 | 20 / 203 / 417 | 127719 | 4660 |
| Illumination strict | 103 | 56 | 0.056 | 2 | 44 | 20 / 306 / 397 | 4529 | 381 |

Fewer physical trials per covered second did not reduce verification
cost. Relative to the recorded high-target quotas, physical time per
covered second rose **2.6× for illumination and 2.3× for mixed**.
Long passes require tracking samples every second and trials replay
growing spacecraft histories. Even refused trials can pay these costs.
The relay rows below use the first run of each design.

| Design and service | Physical s | Trials | Trials per covered s | ms per trial | Covered s | Physical ms per covered s |
|---|---:|---:|---:|---:|---:|---:|
| Illumination quota | 448.258 | 30088 | 0.986 | 14.90 | 30520 | 14.69 |
| Illumination relay | 2907.024 | 24512 | 0.322 | 118.60 | 76048 | 38.23 |
| Mixed quota | 233.247 | 15704 | 0.534 | 14.85 | 29400 | 7.93 |
| Mixed relay | 1234.525 | 21350 | 0.315 | 57.82 | 67804 | 18.21 |

The illumination run refused 79.3% of **all** physical trials, including
retries. Publication retains one final decision per opportunity. Of
12,744 attempted opportunities, 3,071 committed, 1,995 passed individually
but rolled back with their group and 7,678 ended in a physical refusal.
The five reasons below come from those final assessments. They exclude
11,768 earlier refusals superseded by the shorter retry.

| Final refusal reason | Opportunities |
|---|---:|
| Path constraint | 5180 |
| Incoming transition | 2301 |
| Resource feasibility | 186 |
| Outgoing transition | 10 |
| Tracking rate | 1 |

Of the path refusals, 4,329 failed the incoming probe and another 670
failed the incoming path check. Together with the 2,301 incoming timing
failures, 7,300 opportunities failed on incoming motion. Shortening the end
cannot change the incoming motion at a fixed start. Another 610 committed
bookings lasted longer than the 20 s fallback, so they succeeded on the
first attempt. That leaves at most 4,834 opportunities where choosing a
retry end from a failure epoch could help, even assuming every remaining
first refusal supplied a useful epoch. This upper bound is 24.9% of
all 19,446 refused trials. The planner keeps the single minimum-length
retry. The [retry measurements](#physical-trial-reuse-and-collection-cost) above
separate repeated incoming checks from end-dependent work.

The denominator for requested time includes all 2,000 hours, even at the
131 sites without an anchor. The 1,869 resolved sites retained 6,570,961.47 s
of effective time. Gap counts per site include zeroes. Length quantiles
pool individual gaps. All quantiles use nearest ranks.

| Design | Covered s | Effective | Requested | Budget met (permissive) | Zero-gap with all overlaps | Failed / total handovers | Gaps | Count p50 / p90 / max | Length p50 / p90 / max (s) |
|---|---:|---:|---:|---:|---:|---|---:|---|---|
| Illumination | 76048 | 1.157% | 1.056% | 1865 | 0 | 4 / 178 | 3270 | 1 / 4 / 15 | 1845 / 3600 / 3600 |
| Mixed | 67804 | 1.032% | 0.942% | 1867 | 0 | 2 / 46 | 3402 | 1 / 4 / 7 | 1649 / 3600 / 3600 |
| Illumination strict | 1842 | 0.028% | 0.026% | — | 0 | 0 / 4 | 1885 | 1 / 1 / 8 | 3600 / 3600 / 3600 |

The permissive met counts reflect only overlap failures. The strict
screen ruled out 1,864 sites. The other five received some light but
still had gaps. Of the 3,270 illumination gaps, 987 started at an
interior departure. Mixed had 684 such gaps and strict illumination 11.
These dark gaps are separate from failed overlaps joining lit steps.

| Latitude | Resolved | No crossing | Horizon clips | Site too bright | Strict screened | Illumination lit / budget met (permissive) | Mixed lit / budget met (permissive) | Zero-gap with all overlaps (either design) |
|---|---:|---:|---:|---:|---:|---|---|---:|
| 60–70° S | 27 | 130 | 0 | 13 | 27 | 0 / 27 | 0 / 27 | 0 |
| 30–59° S | 425 | 0 | 19 | 0 | 425 | 0 / 425 | 35 / 425 | 0 |
| 29° S–29° N | 837 | 0 | 35 | 0 | 837 | 187 / 837 | 378 / 836 | 0 |
| 30–59° N | 424 | 1 | 16 | 0 | 421 | 296 / 420 | 364 / 423 | 0 |
| 60–70° N | 156 | 0 | 6 | 0 | 154 | 83 / 156 | 94 / 156 | 0 |

No one-hour interval reached the outer shadow limit. A separate five-hour
equatorial dusk test reaches it and records the removed tail. No resolved
site was rejected for insufficient duration. Strict met counts were zero
in every latitude band.

| Design | Schedule | Decision outcomes | Physics | Asset verdicts |
|---|---|---|---|---|
| Illumination | 9217f9d48262 | 7c780201c881 | 33f8e1654b7a | b8868c7ba723 |
| Mixed | c3b334d0b86a | 0882a743563d | 8699bd52ffda | b8868c7ba723 |
| Illumination strict | 08f06cb718a1 | 1e57c4f4d573 | fff3244828a1 | b8868c7ba723 |

Both repeats matched exactly on the four hashes, site records, booking
lengths, work counts, truncations, rejections and credit. Hashes show the
first twelve hex digits of SHA-256. The high quota rows
below are the recorded comparison at the same target. Their 40 s caps,
fixed 20 s cells and twilight windows produced 30,520 and 29,400 credited
seconds respectively. Solar anchoring, clipping, different opportunity
margins and continuing past 40 s change eligible windows, start times,
member sets and resource histories. This changes schedules, decisions
and physical evidence. Strict screening further removes most trials.
The designs use different initial states. All 64 assets passed horizon and
resource checks in both designs, so their verdict hashes agree.

## Service profile fleet days

Both `benchmark_verified_fleet.exs` (global planner) and
`benchmark_refined_fleet.exs`, including the Python timer, take
`--profile ID` or `--profile-mix ID:WEIGHT,ID:WEIGHT`. For example,
`--profile-mix pv-100-1h:1,area-work-3fc:2 --luminous-efficacy 70`
assigns every third site to PV starting at site 0. Omit availability,
quota and custom coverage options. Use one request per site.
See [service profiles](reference_missions.md#service-profiles) for the
targets, sources and index rule. The quota path measures any specified
number of seconds in a window. It remains useful for bounded planning
and for reproducing the earlier experiments.

For a single profile, use the native libraries and admission file from
[continuous service](#continuous-service) with a fresh report directory.

```sh
MIX_ENV=prod python3 packages/orbital_bench/dev/timed_refined_fleet.py 16 \
  --sites 2000 --design illumination --profile event-ambient --coverage-screen \
  --time-blocks --certified-interiors --anchor-step-s 30 --coarse-scan-s 30 \
  --verification-budget 40000000000 --timeout-s 1200 --admission "$ADMISSION" \
  --illumination-nif "$ILLUMINATION" --prepare-nif "$J2" --platform-nif "$PLATFORM" \
  --report-stream "$REPORT" --partitioned-report --publication-only
```

The 400 m² reference mirror with 0.9 reflectivity, 0.8 transmission,
1,361 W/m² solar flux and 45° incidence delivers about 277 kW when
sunlit. With a 0.53° solar diameter and a fully illuminated 1 km radius
disk, a 600 km orbit gives 0.01146 W/m² at zenith and 0.00178 W/m² at
30° elevation (1,075 km slant). These are examples at fixed incidence,
not bounds. Even the 2 lx ambient target requires 0.02041 W/m² at 98 lm/W.

### Strict screen

Each row used a separate 16-spacecraft illumination day, 2,000 sites,
four workers and a 7,100 km enclosing radius. The strict screen rejected
every resolved site before physical trials. The rejected column counts
sites removed earlier during resolution. Screen time covers the budget
tests alone, excluding curve generation. Wall time includes setup through
publication and excludes the separate audit. The runs used an M1 Pro,
one fleet day at a time. Some compilation and tests overlapped the runs.

| Profile | W/m² | Resolved | Rejected | Screened out | Screen ms | Wall s |
|---|---:|---:|---:|---:|---:|---:|
| `pv-100-1h` | 100 | 1,912 | 88 | 1,912 | 117.23 | 12.498 |
| `pv-200-2h` | 200 | 1,912 | 88 | 1,912 | 127.56 | 13.822 |
| `area-work-3fc` | 0.32951 | 1,871 | 129 | 1,871 | 61.47 | 13.559 |
| `area-work-5fc` | 0.54918 | 1,871 | 129 | 1,871 | 61.77 | 13.360 |
| `search-10` | 0.10204 | 1,871 | 129 | 1,871 | 63.54 | 13.670 |
| `emergency-egress` | 0.10984 | 1,867 | 133 | 1,867 | 80.81 | 8.041 |
| `event-ambient` | 0.02041 | 1,867 | 133 | 1,867 | 130.63 | 9.064 |
| `event-sport` | 2.04082 | 1,867 | 133 | 1,867 | 98.65 | 8.835 |
| `lighting-10` | 0.10204 | 1,912 | 88 | 1,912 | 122.46 | 12.928 |

### Partial service

Replace `--coverage-screen` with `--best-effort`. The two switches are
mutually exclusive. The latter relaxes the gap and shortfall budgets,
so a zero-light result can pass. Compare total covered seconds divided
by total effective seconds across resolved sites.

| Profile | Design | Wall s | Curves s | Trials / refused | Bookings | Sites lit | Covered s | Effective time lit |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `area-work-3fc` | illumination | 199.174 | 180.734 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `area-work-5fc` | illumination | 197.828 | 179.482 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `emergency-egress` | illumination | 96.452 | 86.341 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `event-ambient` | illumination | 356.483 | 296.667 | 521 / 379 | 56 | 18 | 549.00 | 0.002971% |
| `event-ambient` | mixed | 109.077 | 98.369 | 28 / 23 | 0 | 0 | 0.00 | 0.000000% |
| `event-sport` | illumination | 122.603 | 111.583 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `lighting-10` | illumination | 132.030 | 115.761 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `pv-100-1h` | illumination | 119.614 | 104.166 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |
| `search-10` | illumination | 198.826 | 180.650 | 0 / 0 | 0 | 0 | 0.00 | 0.000000% |

The illumination fleet held 2 lx for 549 of 18,479,416 effective
site-seconds. No site received its entire interval. All 1,867 resolved
sites met the permissive budgets, including those that received no
light. The mixed fleet made 28 trials and rolled back four incomplete
groups. It earned no credit. Every reported spacecraft passed its
horizon and resource checks.

For the higher targets the available candidate sums failed the planner's
brightness test before a physical trial could start. The curve column
measures generating candidate beam samples. For the ambient illumination
day, physical trials took 40.562 s. These timings explain why the strict
screen is useful for repeated feasibility tests. A strict rejection alone
says nothing about the quantity of partial service available.

The ambient profile delivered some light at 16 spacecraft, so a separate
strict run tested whether quadrupling the fleet could sustain even one
eligible interval. The 64-spacecraft illumination run used a 240 s
deadline and finished in 25.041 s. The screen ruled out all
1,867 resolved sites in 1679.35 ms of budget testing.
This result applies to the discovered windows and the selected design.
It does not bound partial delivery or size an optimal constellation.

### Resolution cost

A separate in-memory timing compared identical 2,000-site inputs and a
one-hour rule from civil dusk. Before sharing the darkness and anchor
crossings, the median of three warmed runs was 1.499 s. After sharing
it was 0.980 s with the same resolved output. Adding the hour before
civil dawn took the median to 0.996 s. Separate instrumented runs counted
10,048 completed bisections before sharing and 6,312 afterward for
either the single or paired case. Both use the same Sun knots. Loading
and checking the catalog took 198 µs and selecting all nine definitions
including hashing took 61 µs (medians of 101 warmed calls). These costs
occur outside the per-pass search.

## Summed site service

Use the [disk and target declaration](reference_missions.md#illumination)
on every request for the same site. Pass the following shared options to
`Orbital.MissionReference.Attitude.Reference.run!/3` for a single site.

```elixir
shared_demand: %{
  sites: %{"south" => %{"priority" => 30,
    "service" => %{"kind" => "time_at_target", "seconds" => 40}}},
  workers: 4, site_change_s: 2
}
```

Use the global planner. Bounded verification consumes one spacecraft at a
time and rejects additive requests. The global planner waits for all
discovery results. It retains compact intervals and model sessions, then
queues one start per opportunity. Each site's grid starts at its earliest
request start and advances by the common booking duration. Only whole
bookings inside eligible windows are considered. UTC fragments share a cap.
At equal epochs higher priorities go first, with ties resolved by site ID.
The planner checks the first sample before sampling the rest of a cell,
ranks distinct assets by descending minimum contribution then asset ID, and
tries eligible substitutes after a refusal. Each asset sees its committed
prefix, including standby, slew, path, energy and static budget checks.
All members commit together when every sampled sum meets the target.
Unsuccessful groups spend verification work but no service or resource
budget. Every opportunity supplies at most one booking. The final audit
rebuilds the physical timelines and resamples the actual groups.

For W eligible windows the priority queue uses O(W) space. Visiting K
candidate starts costs O((W+K) log(W+1)) queue work. A cell with m
candidates and n samples costs O(m log(m+1) + mn) before physical checks.
After a refusal, scanning for enough remaining light costs at most another
O(mn) per refusal. A failed scan skips all remaining physical trials.
Only active candidates on that site are examined. Failed or impossible
demand can exhaust every aligned start. Coverage stops the queue for that
site. The greedy choices need not maximize delivered time.

### Fleet-day measurements with summed light

The 64-spacecraft illumination day credited **30,520 seconds** in 1,526
sets. Of these, 343 needed several spacecraft. The mixed day credited
**29,400 seconds** in 1,470 sets, 121 with several spacecraft. Both
designs passed the horizon and resource checks on all 64 spacecraft.

Each day used 2,000 sites, 40 s per site, 20 s cells, a 30 s anchor and
coarse scan, time blocks, certified interiors and four workers on an
M1 Pro. The production driver was `timed_refined_fleet.py` with native
illumination, trajectory and platform kernels, typed admission, partitioned
publication and a separate post-run audit. Wall time includes startup and
publication and excludes decoding and auditing in the second VM. The
baseline used the former per-window 0.0001 W/m² floor with the trace
probe pointed at the installed interval module. The low control sets
`--site-target 0.0001`. The high case sets `--site-target 0.002`, close to
the 90th percentile (0.00198) of peak booked span sums in the initial
16-spacecraft low illumination run. This is a load test. The four-beam
partial-overlap test separately demonstrates a target beyond every single
member throughout its request.

Times are seconds. Discovery overlaps asset routing in the baseline.
For additive demand the planner waits for discovery, then reads compact
inputs (index column). Scheduling includes that read, cell processing
and the final physical timeline checks. Trials are included in cells.
The rows give 12 hex digits of the booking SHA-256.

| Fleet | Design | Demand | Wall | Discovery | Index | Scheduling | Cells | Trials | Bookings | Credit | Schedule |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 16 | illumination | Former | 49.422 | 1.847 | — | 44.881 | — | — | 706 | 14120 | 10119e5fd5c6 |
| 16 | illumination | Low | 134.696 | 1.673 | 0.166 | 130.142 | 118.721 | 114.175 | 768 | 15300 | cb8eab3fd7b3 |
| 16 | illumination | High | 79.077 | 1.69 | 0.167 | 75.008 | 67.202 | 61.068 | 435 | 7500 | 2e8e14e15622 |
| 16 | mixed | Former | 40.534 | 1.123 | — | 37.09 | — | — | 480 | 9600 | 63dddcbcd61d |
| 16 | mixed | Low | 174.523 | 1.074 | 0.085 | 170.592 | 160.175 | 155.342 | 681 | 13600 | 6f6734d15f88 |
| 16 | mixed | High | 84.989 | 1.066 | 0.08 | 81.524 | 73.084 | 69.262 | 421 | 7820 | 2b822cc089fd |
| 64 | illumination | Former | 163.63 | 6.661 | — | 151.271 | — | — | 2076 | 41520 | 693bdd014ed8 |
| 64 | illumination | Low | 582.99 | 6.282 | 0.619 | 570.046 | 508.259 | 483.344 | 2560 | 50940 | 01f5c07b653a |
| 64 | illumination | High | 562.707 | 6.29 | 0.622 | 550.211 | 500.741 | 448.258 | 2039 | 30520 | 73cfbf301cd3 |
| 64 | mixed | Former | 158.935 | 3.846 | — | 149.792 | — | — | 1692 | 33840 | 3596c3f90456 |
| 64 | mixed | Low | 497.295 | 3.719 | 0.243 | 486.819 | 434.943 | 419.244 | 2327 | 46520 | 4836fc7f9e9d |
| 64 | mixed | High | 295.97 | 3.646 | 0.251 | 287.119 | 247.95 | 233.247 | 1604 | 29400 | 591072999ac5 |

At the high target the 64-spacecraft order was illumination, mixed,
mixed, illumination. Wall times were 554.353, 299.949, 291.990 and
571.061 seconds. The table averages each pair. Schedule, decision,
physics, per-asset verdict, state and design hashes and all search counts
matched within each pair. The other cases are single runs.

| Fleet | Cells visited | First sample passed | Physical trials | Refusals | Sets rolled back | Sets by size, starting at 1 |
|---|---:|---:|---:|---:|---:|---|
| 16 illumination | 59,870 | 4,480 | 5,272 | 4,663 | 159 | 324, 44, 5, 2 |
| 16 mixed | 29,170 | 5,628 | 7,306 | 6,792 | 81 | 365, 23, 2, 1 |
| 64 illumination | 105,417 | 22,413 | 30,088 | 26,733 | 1,048 | 1,183, 228, 83, 19, 4, 8, 1 |
| 64 mixed | 60,256 | 12,161 | 15,704 | 13,765 | 317 | 1,349, 109, 11, 1 |

These high-target counts are in `scheduling_search.site_search`.
A cell can try several assets. A refusal can leave earlier tentative
members short of the target. The final decision per opportunity records
its last physical outcome, including `site_set_incomplete` for such
members. A later attempt can succeed. The journal's tentative selections
therefore cannot be converted directly to delivered time.

In the 64-spacecraft runs the first discovery result preceded the barrier
by about 5.68 s for illumination and 3.16 s for mixed. The major cost
was testing candidate histories. Physical trials took 448 of 501 cell
seconds and 233 of 248 respectively. The residual includes propagation,
batched optical evaluation, queue work, sorting and summation. Chronological
processing revisits failed windows and interleaves assets. It costs more
than the former asset-local routes. Extrapolating the historical large
fleet times below to this planner would be unreliable.

A preliminary build discarding battery checkpoints before every trial
spent 77.435, 96.568, 652.108 and 308.146 seconds scheduling the four
high cases in the order of the counts table. With per-asset checkpoints
the planner reused 63, 285, 267 and 912 prefixes. Booking and verdict
hashes stayed fixed. Work counters in the physics report changed, and
keeping refusal decisions changed the decision hash. The earlier runs
overlapped some package testing, especially the 64-spacecraft illumination
case. The difference does not isolate the speedup from reuse.

The low case is mostly singletons. Counts by size in the same fleet order
are 762, 3 / 679, 1 / 2534, 13 / 2325, 1. Weak individual beams can now
qualify together even at the old numerical floor. The former planner
opened windows only after each beam cleared the floor and covered the
site. It proposed asset-local starts and credited overlapping beam seconds
separately. Removing those gates changes physical window boundaries and
opportunity identities. A common grid then changes start times, asset
competition, transitions and available energy. Consequently schedule,
decision and physics hashes change even at the low target. The high
threshold prunes more cells before physical verification. A lower target
can therefore cost more to plan. Design, initial state and per-asset
verdict hashes are unchanged at each fleet size and design.

### Per-beam cost

`benchmark_indexed_illumination.exs` measures nine warm calls per size.
The table gives median microseconds for 4,096 indexed rows. The native
column measures the dirty-scheduler call on prepacked data. The API
column includes packing and decoding without selected evidence.

| Kernel and inputs | Native | API |
|---|---:|---:|
| ABI 6, trajectory | 927.625 | 4121.917 |
| ABI 7, trajectory | 880.917 | 4055.417 |
| ABI 7, containment | 876.916 | 2065.625 |
| ABI 7, partial overlap | 970.458 | 1481.209 |

The trajectory comparison repeats the same 256 knots, including those
below the horizon. For the two isolated cases pass `contained` or
`partial` as the third argument. Both repeat the same 16 visible knots.
The control uses the fully covered reference site. The partial case uses
a 3 km disk and a reflected-axis displacement across the ground azimuth
of 0.0046 times the range. Only knots with a strictly partial contribution
enter that comparison. The older ABI had no partial-overlap operation.

All older experiments below use the previous service semantics unless
explicitly stated. Their booking counts and credited seconds are historical.

## Complete fleet days at 6,000 spacecraft

**The full fleet day took 17.14 minutes for illumination and 13.18 minutes
for mixed** with ordered routing during discovery. Both designs verified
2,864 bookings, credited 57,280 s and supported all 6,000 horizon and
resource checks. Published report hashes, schedules, decisions, verdicts,
physics digests and replay charges matched the preceding serial routing build.

Each design ran once per build at full scale on an 8-core Apple M1 Pro
with 16 GiB, macOS 26.6.2, arm64, OTP 29.0.5, Elixir 1.20.4 and Rust 1.100.0.
Both finished inside the provisional 30-minute target on this host.
Ratifying 30 minutes and 32 GiB requires an owner decision and a run on the
intended 32-physical-core host.

Each fresh production VM used four workers, one-second J2 RK4 propagation,
30 s anchors and coarse scans, time blocks, certified interiors and the
reference planner's interval, standby and idle proofs. The **global** planner
shared 80,000 s of demand across the fleet (40 s at each of 2,000 twilight
sites, 2,084 request segments). It published the complete partitioned
`mission_analysis.v1` report. Historical bounded-planner runs below use
different scheduling and omit this publication step.

### Routing while discovery runs

The compact global reference planner can start verifying proposals before
the last spacecraft finishes discovery. It keeps one ordered reader and
the existing discovery workers. The bounded planner, external discovery
callbacks, evidence replay and adapters without a replay-safe worker
scope retain their existing paths.

**When a route is final.** Discovery writes batches in manifest order.
The reader waits for more than 12 eligible windows across the fleet.
That count can only grow. At 12 or fewer the planner must still consider
the joint optimum. Above 12 the reader visits spacecraft in ascending
string ID order. It waits for the last batch of each member, including
members with no windows. For example, with numeric manifest order,
`demo-10` must be complete before `demo-2` can spend demand. The writer
announces each completed range only after its last write. The reader
reopens the file and buffers only range descriptors, at most one per
member.

Each step sees exactly the same windows and remaining site demand as the
serial fold. Only accepted activities debit a site, including across the
two UTC fragments of a twilight request. By induction, later discoveries
cannot change a committed step. Independent time or site queues would
need to account for both the shared daily cap and conflicts along each
spacecraft's route.

The reader fetches the real prepared spacecraft and prepares its path
rules and resource models only when it has proposals. These tables are
keyed by spacecraft. Preparation inserts no samples and spends no replay
credits. The reader carries the attitude samples, counters, path cache
and insertion order, release state, route sessions and standby proofs
through the same serial fold. In particular, bounded path cache rotation
still occurs on the same insertion. Shared Sun results start in the final
horizon check. A proposal worker per spacecraft would need to reconcile
these cache effects as well as earlier demand debits.

After discovery the caller validates the entire fleet in the usual order
before accepting the reader's result. Discovery failures take precedence,
then setup failures, then the first routing failure. The caller attaches
the complete model tables to the accumulated state, restores the common
scene and sampler once, and settles replay charges once. This avoids
copying a fleet sampler with every cached contact search. Final transitions,
horizon and resource checks still run on the complete fleet.

**Retained data.** Let U bound final metadata by including every directory
entry and a maximum-width count for every request. Let W be four batch
result credits in bytes. One live append contains a pairs projection and
a routing index. The directory entry is included in U. The complete
group size is a separate admission check on the frames already written. Pairs keep the charged windows, key and packed session
and drop row evidence. The index copies identifiers and start times
already in each window and adds a stop time or a missing marker. Even
with tuple and list framing and a computed floating-point stop, each
projection fits twice the charged ETF payload. Prior frames are on disk.
Discovery keeps its existing checks, including the complete logical
routing group size.

For reservations R and a transient read or new reservation s, the reader
proceeds early only if U + W + R + s fits the retained limit. Otherwise
it waits at that check until discovery publishes the exact metadata M,
then tests M + R + s. The bound never causes a rejection. Discovery never
waits for the reader. The reported retained peak uses the same sequential
charges as before, with final M applied to the largest reader demand.
The physical footprint also includes heaps, transport copies, caches and
the independent in-flight discovery credits.

`discovery_overlap` in the timings identifies the active path.
`route_busy_ms` sums route steps excluding readiness and admission waits.
`route_tail_ms` measures from discovery completion through setup and
receipt of the fold result. `route_suspensions`, `route_suspended_step`
and `route_suspended_ms` describe waits for exact metadata. These
measurements are outside the published report.

#### Full days with the ordered reader

These are single runs against the preceding serial build, using the
[global production driver](#reproducing-a-complete-day). Discovery and
tail use journal boundaries so their sum measures the entire interval
through the start of final transitions. Reader busy time overlaps
discovery and excludes full fleet setup. The audit runs separately.

| Seconds at 6,000 | Illumination, serial → overlapped | Mixed, serial → overlapped |
|---|---:|---:|
| Discovery | 610.09 → 630.41 | 354.42 → 368.34 |
| Serial route interval → reader busy | 267.32 → 337.00 | 267.18 → 378.70 |
| Tail after discovery | 267.32 → 3.73 | 267.18 → 60.11 |
| Combined | 877.40 → 634.14 | 621.60 → 428.45 |
| Final transitions | 81.16 → 77.04 | 90.33 → 88.15 |
| Final horizon | 63.86 → 63.76 | 67.66 → 65.04 |
| Final resources | 126.74 → 124.05 | 122.60 → 119.30 |
| Publication | 101.28 → 102.34 | 62.87 → 62.56 |
| Planner VM | 1,275.92 → 1,028.12 | 991.82 → 790.51 |
| Separate audit | 57.07 → 57.05 | 31.62 → 31.52 |

The combined saving was 91.0% / 72.3% of the old route interval.
Discovery took 3.3% / 3.9% longer than in the serial planner and
1.4% less / 2.2% more time than the isolated discovery controls with
their retained-row digest. At discovery end 5,571 / 790 routes had
started. The internal tail timer through receipt of the result recorded
3.44 / 60.13 s. Journal boundaries include different setup and reporting
overheads.

In mixed, the third route started at 7.85 s and the fourth, `demo-1000`,
at 60.22 s. This gap includes verification of the third route. Across
all 6,000 routes the reader spent 49.13 s outside timed steps, including
waiting for completed ranges. Between starts 4 and 101 the same work
took 207.66 s against 130.12 s in isolation from discovery. At discovery
end, 62 more bookings and 72 physical checks remained. About 55 s of
the tail elapsed before route 3,001 started. Simply changing manifest
order would change cumulative grid and spool charges and could change
which admission failure surfaces first.

| Retained data, decimal MB | Illumination | Mixed |
|---|---:|---:|
| Reservations after steps 1 / 10 / 50 | 2.44 / 19.37 / 83.66 | 1.13 / 8.18 / 27.80 |
| After 100 / 250 / 500 | 112.54 / 130.07 / 136.04 | 45.74 / 60.36 / 68.69 |
| After 1,000 / 2,000 / 3,000 | 138.28 / 138.51 / 138.51 | 78.18 / 83.81 / 84.80 |
| After 6,000 | 138.51 | 84.88 |
| Discovery peak | 5.31 | 3.77 |
| Route peak with final metadata | 142.50 | 88.52 |
| Publication peak with four frame credits | 158.27 | 98.42 |

The retained limit was 2 GiB with 32 MiB per batch result. Neither
reader suspended at any step. Publication set the same high-water mark
as before. One worker reserves fewer publication frames. Complete report
hashes, schedules, decisions, verdicts, physics digests and evaluation
totals matched the serial build at 16, 64 and 6,000 in both designs.
One worker reproduced the four-worker reports at 16 and 64. Both full
days passed independent audit with 6,000 supported horizon checks and
6,000 supported resource checks each.

| Planner physical footprint, MiB | Illumination, serial → overlapped | Mixed, serial → overlapped |
|---|---:|---:|
| Sampled during discovery | 527 → 1,932 | 515 → 1,760 |
| Sampled during final transitions | 4,235 → 2,261 | 3,691 → 3,088 |
| Lifetime peak | 4,235 → 2,803 | 3,691 → 4,099 |

The peak moved to publication for illumination and to the interval
between full fleet setup and final transitions for mixed, while the
reader was still verifying routes. At that point the caller and reader
can both hold live evaluation data. The samples cannot attribute the
spike to a particular allocation. Both runs used `caffeinate -is`, an
11 GiB guard and a six-hour VM limit. Power logs recorded no system
sleep. Planner samples were at most 0.062 s apart and wall and monotonic
durations differed by at most 0.011 s.

#### Small-fleet comparisons

At 64 members the four timed runs per design followed the order
control, candidate, candidate, control in fresh production VMs. The table gives the two-run means in seconds.
Combined time spans the start of discovery through the start of final
transitions. The serial route interval includes setup. Reader busy time
includes route selection and proposal evaluation but excludes waiting
for completed ranges. The tail includes the caller's full setup and join.

| 64 spacecraft | Illumination, serial → overlapped | Mixed, serial → overlapped |
|---|---:|---:|
| Discovery | 6.70 → 6.83 | 3.88 → 4.01 |
| Serial route interval → reader busy | 125.41 → 116.76 | 105.61 → 91.94 |
| Tail after discovery | 125.41 → 110.83 | 105.61 → 88.45 |
| Combined | 132.11 → 117.66 | 109.49 → 92.45 |
| Planner VM | 189.71 → 162.58 | 158.13 → 139.32 |

Three illumination routes and one mixed route started before discovery
finished in each repeat. Overlap alone could save at most the discovery
interval here. The reader also ran on its own heap with smaller model
tables and a sampler without discovery indexes. Busy times changed, and
the final transition interval fell from 46.38 to 34.05 s for illumination.
The comparison does not isolate those effects or host variation.
At 16 members single planner runs took 55.09 / 42.91 s, compared with
66.43 / 45.13 s on the previous build.

A diagnostic build handed off the complete attitude memo. At 64 its
resource replay partitions occupied 162.73 / 126.54 MB and peak planner
footprint reached 3,302 / 1,815 MiB. Physical evaluations are only used
during proposal tracking. Final resource replay needs orientation samples
for booked pairs. Sending only these entries, with all charges preserved,
reduced the partitions to 17.20 / 14.14 MB. Peak footprints averaged
2,504 / 1,465 MiB versus 2,551 / 1,703 MiB for serial controls. The
reader still increases concurrent memory during discovery. The corresponding
sampled discovery peaks averaged 534 / 444 MiB versus 413 / 367 MiB.

### Global discovery with shared pair calculations

Discovery retains a worker's illumination calculation for each selected
request on that spacecraft. The homogeneous site selector previously
stopped at the first possible span, then admission and batch search each
filtered all spans again. The selector now filters once and keeps the
prepared session, assumptions and complete intervals for both consumers.
The batch validates constant model and trajectory metadata once. The
ordinary eligibility, coverage, exclusion, result byte and fallback checks
still apply. This reuse is limited to indexed native summary batches with
at most 4,096 requests and validated common optics. Other requests keep
the ordinary pair calculation.

The worker also indexes the rotating horizon enclosures by time. A binary
search finds the first enclosure whose end **equals or exceeds** the
request start. Both ends are closed. This preserves the number of
blocks checked and the upper bound even at an exact anchor. The worker
had just two trajectory endpoint states but 2,880 rotating enclosures.
Walking that list from the start for every request was costly.

In global discovery a completed final batch can release its worker slot
while the coordinator is still waiting for an earlier member. This
requires a spare result credit and only final grants in the window.
A buffered row still occupies its credit. With four workers and prefetch
depth two there are at most four active workers and eight granted or
buffered payloads. The coordinator prepares inputs, reserves grid work,
folds evidence and appends partitions in manifest order. Multi-batch
workers keep the existing grant rounds. In this earlier build, scheduling started after discovery.

#### Why the two designs differ

The [illumination design](fleet_day_designs.md) concentrates its planes
around morning and evening twilight, where the benchmark puts demand.
The mixed fleet spreads passes over more local times. In the complete
discovery controls, illumination returned 5,292,872 native pairs versus
2,703,469. It scanned 196,234,366 versus 66,380,440 fine seconds, or
37.1 versus 24.6 s per pair. Together those factors explain the 2.96×
fine work. The previous production runs published 2,974,552 versus
1,187,916 windows and charged 4.69 versus 1.55 billion grid samples.

Separate 45 s traces on the original build covered 296 and 515 members
of the 6,000-member manifests. The table gives means per member and
10th–90th percentiles. Durations sum over requests and can exceed one
day. Candidate spans precede the final request and proof restrictions.
Grid charges include edge allowances. Fine scan measures actual search.

| Per member | Illumination | Mixed |
|---|---:|---:|
| Candidate pairs | 882 (830–937) | 451 (312–744) |
| Candidate seconds | 771,521 (559,838–933,510) | 254,149 (124,710–546,930) |
| Grid samples | 780,651 (567,083–942,419) | 257,766 (127,040–554,004) |
| Fine seconds | 32,622 (19,460–40,690) | 11,033 (5,766–17,372) |
| Windows | 494 (409–637) | 198 (117–322) |
| Worker busy ms | 513 (459–559) | 242 (172–388) |

All four twilight shells averaged 867–896 pairs and 466–516 windows
per member. The six mixed shells averaged 413–480 pairs and 166–218
windows. The contrast holds across shells. These are observations of the
two designs together with their fixed demand, not an isolated experiment
on inclination or ascending-node time.

#### Time inside discovery

The same traces timed the following phases in milliseconds per member.
Nested measurements overlap their parent. Busy covers preparation and
execution, including GC and scheduling delay within those calls.
It excludes spawn, grant waits and sending the result.

| Worker phase | Illumination | Mixed |
|---|---:|---:|
| Source and screen build | 57.5 | 55.3 |
| Of which source / native screen and unpacking | 4.7 / 47.0 | 4.6 / 44.9 |
| Request selection | 40.3 | 20.2 |
| Admission estimate | 81.8 | 29.6 |
| Batch search including input preparation | 193.1 | 70.5 |
| Of which native search | 107.7 | 38.5 |
| Pair processing including evidence and accounting | 140.0 | 66.3 |
| Of which decode / result size | 30.1 / 1.6 | 11.9 / 0.6 |
| Interval filtering across admission and search | 140.5 | 48.3 |
| Model preparation across phases | 6.6 | 3.3 |

The extra 271 worker-ms consisted mainly of 123 ms more batch search,
74 ms more pair processing and 52 ms more admission. The full isolated
controls spent 3,015 and 1,440 worker-seconds busy. Dividing those by
four times wall gives 87.1% and 72.8% timed occupancy. The ratio of busy
time divided by the ratio of occupancy gives 1.75× wall. More variation
between mixed members left more finished workers waiting for the head.

| Coordinator and transfer measurements, ms per member | Illumination | Mixed |
|---|---:|---:|
| Prepare trajectory on coordinator, full isolated control | 1.22 | 3.48 |
| Project shard | 0.09 | 0.15 |
| Start worker | 5.45 | 5.29 |
| Send result on worker | 2.56 | 0.99 |
| Fold rows on coordinator | 1.72 | 0.93 |
| Append partition | 18.06 | 7.57 |
| Of which encode and compress / write | 15.75 / 0.17 | 6.50 / 0.11 |
| Benchmark digest only | 14.85 | 6.49 |

The first three worker closures measured 9.44 MB each in external term
format. Their returned payloads measured 4.04–4.55 / 2.41–2.66 MB.
Those sizes estimate transfer volume and include shared binaries.
The send timer does not measure time queued for ordered receipt.
Coordinator-only GC traces recorded 1.54 / 2.08 s in 45 s, overlapping
the above intervals. Encoding overlapped worker searches and actual
writes took under 0.2 ms per member, so the coordinator kept the encoder.
The isolated digest adds work to each retirement. The first clean and
instrumented 64-member controls took 9.53 and 9.56 s for illumination
and 5.61 and 5.78 s for mixed.

Two sets of 32 s probes on the 6,000-member manifests compare pair
reuse alone with early refill enabled. Shares below integrate four
slots from the first open through the last trace event, including
partial slots. Result wait ends at receipt into the buffer or direct
consumption. Retirement includes fold, append and benchmark digest
only while the slot is still occupied. The coordinator also retires
buffered rows while replacement workers run.

| Slot time | Illumination, reuse → refill | Mixed, reuse → refill |
|---|---:|---:|
| Preparation and execution | 83.69% → 86.12% | 70.41% → 76.53% |
| Plan ready to grant received | 1.36% → 2.04% | 2.71% → 3.60% |
| Result ready to receipt | 4.38% → 2.14% | 15.66% → 9.47% |
| Receipt through retirement | 7.71% → 6.85% | 5.76% → 5.22% |
| Open through worker start | 2.43% → 2.45% | 5.15% → 4.88% |
| Other gaps | 0.43% → 0.40% | 0.31% → 0.30% |

The final probes buffered 37 of 292 and 103 of 515 received results,
including 4 and 84 that passed a slower head. The mixed probe stopped
with one buffered result still awaiting its turn. The window reached five
and six slots respectively, never the eight-credit limit. A pending
plan took precedence at 548 / 928 coordinator decisions, including
races with the head result. The remaining 254 / 411 decisions closed
finished slots. A mixed probe with depth three completed the same
514 members in 32.06 instead of 32.11 s with the identical retained
hash. Increasing the credit limit did not address the wait.

Of the mixed pool's 9.47 percentage points waiting for receipt, 4.22
coincided with a pending plan, 1.93 with fold and append, 1.85 with
the digest and 1.40 with opening another slot. The coordinator spent
58% of elapsed time waiting for plans or head results in the pending
plan branch. Encoding averaged 6.32 ms of 7.38 ms append per member.
A diagnostic without compression reduced append to 5.02 ms but grew
partition bytes per member nearly sevenfold. Time per fully retired member
after startup changed from 59.55 to 58.18 ms across slightly different
prefixes. Moving the full encoder to workers would add roughly 1.58 ms
per member at perfect four-way throughput, before accounting for any
transfer savings. These probes give little evidence that the coordinator
is saturated or that changing the partition transport would pay.

#### Isolated discovery comparisons

Each run used a fresh production VM. At 64 members the two pairs ran
in opposite orders. The table shows arithmetic means there and single
runs elsewhere. Wall includes the deterministic retained-row digest
through the last append. Busy sums all workers. Peak RSS uses the
largest sampled value for each build and size.

| Fleet | Wall s, before → after | Reduction | Worker s, before → after | Peak RSS MiB, before → after |
|---|---:|---:|---:|---:|
| Illumination 16 | 2.803 → 2.108 | 24.8% | 8.67 → 6.05 | 375 → 349 |
| Mixed 16 | 2.085 → 1.382 | 33.7% | 5.18 → 3.57 | 355 → 318 |
| Illumination 64 | 9.760 → 7.079 | 27.5% | 33.02 → 23.16 | 378 → 390 |
| Mixed 64 | 5.739 → 4.243 | 26.1% | 15.74 → 11.78 | 362 → 339 |
| Illumination 6,000 | 865.73 → 639.63 | 26.1% | 3,015.00 → 2,199.63 | 485 → 477 |
| Mixed 6,000 | 494.72 → 360.50 | 27.1% | 1,439.68 → 1,097.41 | 462 → 483 |

Timed occupancy at 6,000 changed from 87.1% to 86.0% for illumination
and 72.8% to 76.1% for mixed. Most of the gain came from doing less
work. At 64 the intermediate build with pair reuse alone took 7.17
and 4.49 s in a single pass. The final comparison measures the combined
change. The admission timer now measures the charge calculation after
the selector has found the intervals, so its decrease alone overstates
the saving.

All six retained-row hashes, native pair counts, evaluation totals and
fine durations matched without reference retries. At 6,000 that included
5,473,000,282 and 1,883,702,083 evaluations. For reproduction, use the
[verified fleet driver](#reproduction) with the release illumination,
platform and J2 preparation libraries. Add `--discovery-only`,
`--prepare-nif` and `--platform-nif` with the corresponding library paths.
Set `--retained-mib 2048`, `--prefetch-batches 2`, `--workers 4`,
`--sites 2000`, the design and the asset count. Omit the probe deadline
for the complete comparison.

#### Complete days after the discovery changes

These runs use the [global production driver](#reproducing-a-complete-day)
without the isolated digest observer. The control used parallel idle
horizon preparation. Each design ran once per build at 6,000. Route
and transition intervals use phase markers. Audit runs separately.

| Seconds | Illumination, before → after | Mixed, before → after |
|---|---:|---:|
| Discovery | 861.77 → 610.06 | 485.72 → 354.38 |
| Ordered routes and proposals | 270.87 → 267.32 | 263.47 → 267.18 |
| Final transitions | 86.87 → 81.16 | 90.28 → 90.34 |
| Final horizon | 64.98 → 63.86 | 65.06 → 67.66 |
| Final resources | 126.51 → 126.74 | 120.49 → 122.60 |
| Publication | 109.07 → 101.28 | 63.16 → 62.87 |
| Planner VM | 1,545.90 → 1,275.92 | 1,114.03 → 991.82 |
| Separate audit | 56.32 → 57.07 | 31.30 → 31.62 |

Production discovery fell 29.2% and 27.0%. The serial planner spent
48% and 36% of its time there. Ordered routes came next in both designs.
The new runs spent 11.07 / 23.42 s preparing trajectories on the
coordinator and 127.27 / 52.46 s appending partitions, overlapping
2,155.31 / 1,087.31 worker-seconds. The difference between isolated
and production runs includes setup, digest and host variation.

Complete report hashes, schedules, decisions, verdicts, physics and
replay counts matched at 16, 64 and 6,000 for each design. At full size
the grid charges matched exactly, as did 303,592,758 / 343,924,616
replay evaluations. No worker losses, timeouts or serial fallbacks
were recorded.

Peak sampled planner RSS during discovery changed from 607 to 539 MiB
and 506 to 526 MiB. Whole-planner RSS peaked during final transitions
at 4,045 / 3,701 MiB, up from 3,294 / 3,196 MiB. Lifetime peak physical
footprint rose from 3,420 / 3,250 to 4,235 / 3,691 MiB. The runs do
not establish why the later peaks grew. Both used `caffeinate -is`,
the 11 GiB guard and a six-hour VM limit. Power logs showed no system
sleep. Maximum planner watchdog gaps were 0.085 / 0.061 s and absolute
wall versus monotonic clock differences were 0.038 / 0.023 s.

The VM journal sampled final transitions only three or four times
per run. Peak sampled process memory changed from 954 to 1,964 MiB
for illumination and from 1,492 to 1,491 MiB for mixed. Total VM
memory at its largest transition sample changed from 1,038 to 2,046
and 1,573 to 1,574 MiB, respectively. Binary memory remained below
9 MiB and ETS near 26.5 MiB. Process memory at entry to the next
stage was 806 → 808 and 809 → 811 MiB. The illumination samples show
a temporary process memory increase, while the mixed samples missed
the physical spike. The VM and OS peaks were sampled at different times.

Pair plans live only in the discovery worker. In this serial build the stream drained
buffered rows and closed the workers before scheduling. The selector predicates
are local to discovery. The scheduler receives the original refinement
and the partition directory, which retains offsets and counts. None
of those three temporary structures is part of the scheduling input.

### Parallel idle horizon preparation

After final transitions, the coordinator groups the booked activities by
spacecraft. For a ready idle spacecraft it constructs the terminal motion
as a worker slot opens. A worker receives the original J2 anchors for that
spacecraft, the matching environment, the terminal plan and the applicable
path rules. It attempts the same stationary enclosure as serial replay.
The worker spends no evaluation budget.

The coordinator settles results in sorted spacecraft order. It checks the
moving prefix and endpoints, charges path evaluations, updates the shared
Sun results and rotates the bounded path cache in the original order.
A valid but inconclusive result goes directly to sampled replay. On worker
loss or timeout the coordinator repeats preparation inline. The pool uses
the same ordered lookahead as final resources, with dispatch paused at
128 buffered results or 16 MiB. Already running tasks can still finish.
The two stages have separate pools so that battery proofs need not be held
across the horizon stage.

This requires parallel global feedback, compact path replay, idle horizon
bounds and a deterministic reference shard that preserves the original
sampler, scene and limb lookup. Resource replay is optional. One worker,
booked spacecraft, explicit boundary terminals and named mode phases
keep inline checks. The benchmark records worker preparation separately
from coordinator checks. Summed worker durations overlap each other and
coordinator work.

#### Ordered comparisons

Each entry is the mean of two fresh VM runs per build, in opposite orders.
The 16 and 64 spacecraft runs used all 2,000 sites. To isolate an
idle-heavy workload, the 512 spacecraft illumination day used the same
command with `512` and `--sites 16`. The control was the preceding
serial horizon implementation with the same native libraries. Both builds
used four workers for discovery and resources. All times are seconds.

| Design and size | Idle | Horizon, serial → parallel | Whole VM, serial → parallel | Replay evaluations |
|---|---:|---:|---:|---:|
| Illumination 16 | 0 | 0.87 → 0.86 | 64.88 → 62.88 | 21,207,886 |
| Mixed 16 | 1 | 0.80 → 0.78 | 47.67 → 47.73 | 23,809,943 |
| Illumination 64 | 3 | 4.60 → 2.66 | 193.59 → 196.23 | 68,721,837 |
| Mixed 64 | 1 | 3.26 → 1.61 | 154.90 → 158.31 | 74,881,664 |
| Illumination 512 | 496 | 15.08 → 3.52 | 38.69 → 27.70 | 17,781,489 |

The smaller fleets spent almost all horizon time on booked spacecraft.
At 64, booked checks took less time in both designs. The overall VM ran
2.6–3.4 s longer at that size despite the stage saving. At 512, mean
certificate preparation fell from 13.95 coordinator seconds to 10.24
summed worker seconds. The stage took 77% less elapsed time. Report hashes, schedules,
decisions, verdicts, physics digests and replay counts matched in every pair.

#### Where the time went

In a separate serial 512-member trace, idle checks took 14.29 s. Preparing
certificates accounted for 14.01 s and the remaining checks for 0.28 s.
No idle check entered the fixed-hold path kernel. The 16 booked checks took
0.87 s, including 0.43 s in the native hold wrapper. Retaining all 512 rows
took about 1 ms. These timings use monotonic call and return timestamps.

Coordinator garbage collection overlapped 9.43 s of idle checks, including
4.54 s in major collections and 4.89 s in minor collections. Idle checks
with a major collection averaged 30.89 ms versus 11.76 ms without one.
Subtracting collection intervals left 9.90 and 8.99 ms respectively.
The slowest idle check was 39 ms. The trace did not reproduce the roughly
260 ms group in the serial 6,000-member runs, so its cause at that scale
remains uncertain.

Before narrowing the worker input, a separate trace of 496 worker preparations
averaged 21.66 ms each, including 0.31 ms of major and 2.83 ms of minor collection. The elapsed
remainder includes scheduling delays and contention.

#### Trajectory projection and the worker input

The trajectory store keeps the latest spacecraft's packed rows available
for immediate discovery. During replay, reading that entire entry before
checking its spacecraft ID put a reference to an unrelated large binary
on the coordinator's heap on almost every miss. The lookup now matches
the ID inside ETS. Idle workers also receive only trajectory sources,
path rules, modes and sessions. The discovery site index, optical search
closures and activity bindings stay on the coordinator.

Three instrumented 512-member illumination days used all 2,000 sites
and a 16 MiB trajectory spool allowance to force the same checkpoint
layout as the full fleet. All three reports matched. The table shows
mean milliseconds per idle member across 290 jobs. Projection includes
plan construction. Columns give successive changes to the parallel build.

| Measurement | Full replay input | Narrow input | Narrow input and ETS match |
|---|---:|---:|---:|
| Encoded job size (bytes, sampled maximum) | 1,427,967 | 72,848 | 72,848 |
| Coordinator projection | 20.83 | 19.06 | 0.03 |
| GC during projection | 20.77 | 19.01 | 0.00 |
| Coordinator idle check after projection | 10.67 | 8.97 | 1.38 |
| Worker preparation | 43.85 | 35.36 | 35.10 |
| Limb clearance within preparation | 11.85 | 4.20 | 4.05 |
| Restoring checkpoints within preparation | 12.87 | 13.11 | 13.11 |

The full horizon, including 222 booked checks, took 33.94, 30.73 and
12.14 s respectively. Plan construction and the environment lookup each
averaged about 0.02 ms in the last run. Computing motion bounds took
25.63 ms including restoration. The 16-site comparison above stored
dense anchors within the default 512 MiB allowance. Its worker probe
spent 12.13 ms on motion bounds and under 0.01 ms on restoration. For
the full fleet the dense rows would exceed that allowance, so workers
rebuild the day of J2 states from checkpoint seeds.

#### Final fleet measurements

The preceding native battery runs are the serial controls. Each design
ran once per build at 6,000 members. The route interval runs from candidate
scheduling to final transitions. Phase markers approximate the route and
transition boundaries. The separate audit is outside planner VM wall time.

| Measurement | Illumination, serial → parallel | Mixed, serial → parallel |
|---|---:|---:|
| Discovery (s) | 862.15 → 861.77 | 486.42 → 485.72 |
| Ordered routes and proposals (s) | 279.23 → 270.87 | 307.42 → 263.47 |
| Final transitions (s) | 101.82 → 86.87 | 105.70 → 90.28 |
| Final horizon (s) | 515.57 → 64.98 | 307.48 → 65.06 |
| Final resources (s) | 129.53 → 126.51 | 127.89 → 120.49 |
| Publication (s) | 109.14 → 109.07 | 62.98 → 63.16 |
| Whole VM (s) | 2,023.30 → 1,545.90 | 1,423.69 → 1,114.03 |
| Separate audit (s) | 55.59 → 56.32 | 31.87 → 31.30 |
| Replay evaluations, unchanged | 303,592,758 | 343,924,616 |

Discovery now accounts for 56% and 44% of wall time. Ordered routes and
proposals are next. The trajectory lookup also serves other stages. One
pair per design cannot isolate its effect on each of them.

An intermediate parallel build still carried discovery inputs and fetched
the latest trajectory before testing its ID. Horizon time was 162.69 /
176.12 s. Projecting worker inputs alone took 46.84 / 52.05 s. With the
narrower input and ETS match, projection took 0.20 s per fleet. The pool
averaged 3.19 / 3.17 active tasks between the first start and last finish,
up from 1.56 / 1.47. Peak concurrency was four. The ready buffer peaked
at two results and 8,682 encoded bytes in both runs.

All 5,729 / 5,706 idle preparations succeeded without timeout, worker loss
or fallback. Worker preparation averaged 35.99 / 35.96 ms. The coordinator
spent 8.82 / 8.66 s checking idle members after preparation and 13.18 /
14.14 s on booked checks. These intervals overlap worker time. Idle
coordinator checks exceeding 100 ms fell from 1,419 / 705 to one in each
design. No worker preparation exceeded 56 ms.

Planner peak sampled RSS was 3,294 / 3,196 MiB and lifetime peak physical
footprint was 3,420 / 3,250 MiB. The runs used `caffeinate -is`, the
11 GiB guard and a six-hour deadline per VM. Neither power log showed
system sleep. Maximum planner watchdog gaps were 0.072 / 0.061 s and
wall and monotonic elapsed times differed by 0.010 / 0.036 s.

### Sampled battery replay

The following measurements predate parallel horizon preparation.

The optional platform library advances a compact replay one motion phase at
a time. It uses the same J2 anchors, geocentric Sun positions, apparent
disk overlap and frozen midpoint power as the scalar callbacks. Stationary
phases reuse the inertial panel normals. Moving phases evaluate the original
phase clock and Hamilton rotations, including the normalizations in the
motion, pointing and panel models. The initial zero-duration evaluation and
activity pointing stay in Elixir. No cadence or mandatory edge is skipped.

Before charging anything, the runner checks the interval limit for the
whole cadence. Uniform ticks start at each phase origin. Mandatory edges
win ties. A regular tick must admit a midpoint to each surrounding mandatory
edge. If two consecutive epochs cannot be split, scalar replay handles them. The native fold
retains the first minimum, the integer or floating-point type of clipped
energy, extrema, margins, unserved and curtailed energy. A failed check,
invalid geometry or unresolved midpoint hands the uncommitted interval
and the rest of that phase to the scalar callbacks for evidence.

A resource evaluation still means one step, including the initial step.
The full segment must fit the remaining resource and admission budgets.
Only the supported prefix is charged in bulk. Shared fleet counters, active
work budgets and tight segments use scalar charging. Ordered worker
settlement and prefix cache hits keep their original counts. The same fold
serves scheduling and final checks. A missing library, unrecognized sampler,
uncovered scene or retained sample traces use the existing callbacks.
Each deterministic finite-Sun battery with a matching reference timeline
has a separate native context. All models use the same phase grid and
union of mandatory edges. Other models can run scalar callbacks alongside
native battery and [stationary wheel replay](reaction_wheels.md#compact-replay-of-stationary-holds).
The early energy screen and route certificate remain single-battery
optimizations so multi-model rejections retain every model's evidence.

With stage timing enabled, `resource_sampled_replay` includes
`resource_battery`, `resource_wheels`, `resource_recorder`, `resource_thermal`
and `resource_other`. The nested `battery_kernel` and `wheels_kernel`
timings include attempted batches. `battery_native_hold` and
`wheels_native_hold` count committed native intervals. Each model family
reports `_prefix_hits` and `_intervals_reused` separately, for example
`wheels_prefix_hits` and `battery_intervals_reused`.

Build and load the library as in [Reproducing a complete day](#reproducing-a-complete-day).
Omit `--platform-nif` and select `--path-kernel reference` for scalar replay. The dirty CPU calls accept at most
one day and 200,000 intervals per segment. If a segment exceeds either
limit, that entire cadence uses the scalar grid and callbacks. A multi-day
hold can therefore disable acceleration. When replacing a library, stage
it and rename it atomically as `tools/build_rust_nif` does. Overwriting a
mapped file in place can invalidate the code signature and terminate the VM.

Four concurrent single-panel
holds of 172,800 intervals took 37.7–39.1 ms per call over four repetitions
on eight dirty CPU schedulers. This measures the kernel on a synthetic
uniformly lit trajectory. It excludes timeline preparation and reporting.

#### Replay profile

A separate four-member, 96-site day instrumented individual callbacks.
For the first illumination and mixed members, the full booked job took
5.80 / 5.78 s. State sampling used 0.65 / 0.64 s, motion 0.63 / 0.59 s
and model steps 2.99 / 3.01 s. Within the steps, environment lookup used
1.61 / 1.63 s (including 0.18 / 0.19 s of Sun interpolation and 0.89 /
0.90 s of Earth rotation), finite-disk geometry 0.45 / 0.45 s and battery
balance 0.20 / 0.20 s. Accounting took 0.064 / 0.067 s, grid preflight
0.026 / 0.027 s and counting and measuring intervals 0.051 / 0.057 s.
These nested timers add overhead. Separate uninstrumented mean booked
job times fell from 4,992 to 94 ms and from 5,041 to 70 ms, respectively.

With only stationary phases accelerated at 64 members, moving phases
consumed 21.66 of 30.38 sampled worker-seconds for illumination and 18.86
of 26.42 for mixed. Both exceeded 71%, which motivated evaluating moving
phases in the same kernel.

#### Paired fleet days

The table gives mean seconds over two opposite-order pairs per design
and size, scalar → native. Each fresh production VM planned the full day
and published the partitioned report. Both builds used native preparation,
path checks and contact search. The first two columns sum overlapping
worker times. Sampled time excludes grid preflight. The coordinator column
measures sampled replay during scheduling. Final resources and VM wall
are elapsed times. Separate audits are outside VM wall.

| Fleet | Booked sampled | All booked work | Coordinator sampled | Final resources | VM wall |
|---|---:|---:|---:|---:|---:|
| Illumination 16 | 200.37 → 2.36 | 200.91 → 2.99 | 144.05 → 1.64 | 50.87 → 1.07 | 261.40 → 63.64 |
| Mixed 16 | 182.68 → 1.72 | 183.18 → 2.12 | 335.62 → 4.28 | 49.52 → 0.81 | 442.85 → 47.60 |
| Illumination 64 | 723.94 → 7.46 | 725.87 → 9.17 | 128.40 → 1.21 | 186.04 → 3.30 | 513.58 → 191.21 |
| Mixed 64 | 747.04 → 6.92 | 748.94 → 8.42 | 334.07 → 5.87 | 190.75 → 2.88 | 690.48 → 158.06 |

At 64 members the sampled worker time ratios were 97.0× and 108.0×.
Native replay covered 13,632,183 / 14,110,352 positive-duration intervals
(99.20% / 99.35%). The remaining 110,472 / 91,674 intervals were activities.
Neither design needed a scalar suffix. Complete report hashes, schedules,
decisions, verdicts, physics digests and evaluation counts matched across
both builds and all four runs per fleet. Byte parity was measured on this arm64
host. Other platforms may use different math libraries.

#### Battery and reaction-wheel replay

On a 64-spacecraft mixed day with 2,000 sites, 40 s demand and a 60 s
resource cadence, two production runs per build in opposite orders gave
the following means. Both builds checked wheel momentum and torque.
Sampled replay includes native kernel time.

| State-dependent slew timing | Wall before → after (s) | Sampled replay before → after (s) | Bookings |
|---|---:|---:|---:|
| Off | 443.7 → 205.8 | 266.2 → 13.6 | 2,326 |
| On | 456.6 → 234.3 | 257.3 → 13.5 | 2,325 |

All schedules, states and rejection evidence matched within each pair.
Prefix reuse saved 4,878,562 model evaluations with timing off and
4,853,228 with timing on, including one initial evaluation per prefix
hit. Only `model_evaluation_count` and the digests covering that count
changed. Battery-only mixed and illumination days at their usual cadences
retained all eight digests, with mean wall changes of +0.54% and −1.34%.

#### Full fleet with native battery replay

Each comparison uses the preceding fused-contact run as its control. Each
design ran once per build. Booked and coordinator times are included in
other stages and should not be added to VM wall.

| Measurement | Illumination | Mixed |
|---|---:|---:|
| VM wall (s) | 2,995.87 → 2,023.30 | 3,110.09 → 1,423.69 |
| Final resources (s) | 842.12 → 129.53 | 905.86 → 127.89 |
| Booked sampled worker time (s) | 2,837.46 → 19.03 | 3,080.18 → 20.44 |
| All booked worker time (s) | 2,844.86 → 27.16 | 3,087.88 → 29.32 |
| Coordinator sampled time (s) | 232.83 → 2.78 | 783.27 → 15.38 |
| Final horizon (s) | 517.43 → 515.57 | 417.11 → 307.48 |
| Native motion intervals | 60,825,718 | 66,058,498 |
| Scalar activity intervals | 151,718 | 156,794 |
| Total replay evaluations | 303,592,758 | 343,924,616 |
| Planner peak RSS / physical footprint (MiB) | 3,488 / 3,595 | 3,267 / 3,272 |
| Separate report audit (s) | 55.59 | 31.87 |

The 271 / 294 booked members needed no scalar suffix on accelerated
segments. The kernel covered 99.75% / 99.76% of positive-duration booked
intervals. Initial checks and activity pointing kept their original charges.
The published manifests matched the controls byte for byte. Changes outside
battery replay, including the variation in mixed horizon time, cannot be
attributed to this kernel from one full-scale pair.

Both runs used `caffeinate -is` on AC power, an 11 GiB memory guard and
a six-hour deadline per VM. Neither guard fired. The power logs showed no
system sleep. Maximum planner watchdog gaps were 0.063 / 0.065 s, and
wall and monotonic elapsed times differed by 0.014 / 0.006 s. The benchmark
build preceded review fixes for adjacent rounded ticks, integer cadence
and resume terms, and signed zero at the storage floor. Those cases have
separate exact parity tests. The fleet used float cadences, well-separated
regular ticks, positive reserves and no prefix stops.

### Finite-Sun contact search

The following measurements predate native battery replay.

A prepared Earth J2 trajectory and a covered, source-bound Sun table let the
platform library evaluate outer, umbral and antumbral margins together.
The kernel interpolates the geocentric Sun **position** before subtracting
the spacecraft position. Each sign change uses scalar bisection on the
original grid. Elixir evaluates the reported midpoint again for the event
metadata and checks the margin exactly. The report retains logical counts
of unique source epochs and per-function evaluations, including shared
bisection epochs. The resource cache still distinguishes sampler identities.

The platform `solar_contacts` entry point runs on a dirty CPU scheduler with
limits of one day, 10,001 grid points, 100,000 logical evaluations including
state queries, 128 iterations per root and 512 roots. An unloaded platform library,
unrecognised sampler, mismatched scene, insufficient coverage, unresolved
geometry, near-zero grid margin, exhausted budget or midpoint disagreement
returns the entire search to the scalar implementation. Stage counters
`solar_contact_native` and `solar_contact_fallback` include the usual worker
prefixes when applicable. An already cached result needs neither search.

The reference policy checks every 20 s and bisects to a 0.01 s bracket.
The [NAIF occultation search guidance](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/FORTRAN/spicelib/gfoclt.html)
explains why check spacing limits discovery independently of root precision.
A grazing pass between checks can still be missed. The idle energy bound
uses independent full-sun enclosures. The final horizon verifies attitude
and blocked optics and makes no solar contact search. All 160 instrumented
idle cases made exactly one search during resource assessment.

#### Idle-day measurements

Use the [idle horizon driver](#stationary-idle-horizon-verification) with
`--assets 16` or `--assets 64` and add `--illumination-nif /path/to/illumination`
to load the fused kernel. Omit that flag for the current linear scalar path.
Compare the `resource_boundary_search` and `final_resources` stage timers.

Each prefix member ran independently with an empty schedule, a full day of
30 s anchors and the native path library. Two opposite-order pairs per
design and size used fresh production VMs. Times below are mean milliseconds
per member. The linear-only control ran once and changed just the exact-zero
neighbour pass. The complete resource stage includes the grid and certificate.
All 320 accelerated assessments used the native kernel and were supported.

| Design | Members | Original search | Linear only | Fused search | Search speedup | Complete resources, original → fused |
|---|---:|---:|---:|---:|---:|---:|
| Illumination | 16 | 255.42 | 167.51 | 5.40 | 47.3× | 310.43 → 59.81 |
| Illumination | 64 | 253.77 | 173.41 | 4.42 | 57.4× | 307.58 → 58.74 |
| Mixed | 16 | 264.72 | 164.87 | 6.66 | 39.8× | 316.86 → 60.12 |
| Mixed | 64 | 259.94 | 168.22 | 6.11 | 42.5× | 309.57 → 56.37 |

Separate instrumented controls timed the scan, neighbour pass and interval
processing by function. The first function pays for shared grid states.
The last two columns are **included** in the function totals. These probes
add overhead and exclude final report assembly from the function totals.

| Design | Members | Outer ms | Umbra ms | Antumbra ms | Neighbour pass ms | Bisection ms |
|---|---:|---:|---:|---:|---:|---:|
| Illumination | 16 | 110.35 | 83.78 | 76.26 | 90.62 | 8.37 |
| Illumination | 64 | 113.02 | 84.56 | 81.09 | 94.19 | 8.34 |
| Mixed | 16 | 116.81 | 84.63 | 78.53 | 94.38 | 12.49 |
| Mixed | 64 | 117.34 | 94.17 | 82.13 | 100.75 | 16.51 |

Across the four controls, sampling grid states took 17.7–18.0 ms, environment
queries 77.9–80.6 ms and geometry 25.0–26.1 ms. The checked callback including
memoisation and metadata handling took 140.6–144.3 ms, of which 36.5–38.7 ms
remained after environment and geometry. A separately instrumented native
scan and refinement took 1.00–1.08 ms combined, including 0.54 ms for J2,
0.10 ms for Sun interpolation, 0.14 ms for the three margins together and
0.09–0.17 ms for bisection. Preparation, transfer and Elixir report work
are included in the uninstrumented search times above.

#### Global scheduling and replay

The same two opposite-order pairs used the full global demand and partitioned
publication described above. The table gives mean seconds per fleet day.
Coordinator and worker contact timers include cache lookups. The coordinator
usually searches booked members during scheduling, so booked replay normally
finds a cached result. Only 0, 1, 3 and 1 members respectively were idle.
The worker columns are sums of elapsed time across jobs and can overlap.

| Fleet | Coordinator contacts | Idle worker contacts | Booked worker contacts | All idle worker time | Final resources | VM wall |
|---|---:|---:|---:|---:|---:|---:|
| Illumination 16 | 10.320 → 0.441 | 0 → 0 | 0.0035 → 0.0028 | 0 → 0 | 86.42 → 51.14 | 317.89 → 262.46 |
| Mixed 16 | 11.625 → 0.644 | 0.713 → 0.0074 | 0.0046 → 0.0035 | 0.918 → 0.073 | 57.36 → 49.67 | 533.60 → 444.17 |
| Illumination 64 | 36.384 → 2.598 | 1.946 → 0.0216 | 0.0173 → 0.0164 | 2.503 → 0.206 | 189.35 → 184.42 | 559.23 → 508.94 |
| Mixed 64 | 40.851 → 3.217 | 0.663 → 0.0075 | 0.0236 → 0.0247 | 0.849 → 0.071 | 194.73 → 190.85 | 758.77 → 711.56 |

All 320 native searches completed without fallback. Complete published report
hashes, schedules, selection decisions, verdicts, physics digests, credited
time and replay charges matched the controls. These comparisons establish
parity on the measured arm64 host only. The original controls used the
scalar search throughout.

Background work varied substantially, especially on the first 16-member
controls. Their individual wall times were 364.43 and 271.36 s for
illumination and 630.18 and 437.02 s for mixed. The second mixed control
was faster than either accelerated VM. Use the contact timers for attribution.
Both 64-member controls that crossed a host sleep were excluded and repeated
before the accelerated runs. The replacement runs matched the original hashes.

#### Full fleet with fused contacts

| Measurement | Illumination | Mixed |
|---|---:|---:|
| VM wall (s) | 2,995.87 | 3,110.09 |
| Final horizon (s) | 517.43 | 417.11 |
| Final resources timer (s) | 842.12 | 905.86 |
| Booked / idle worker seconds | 2,844.86 / 454.67 | 3,087.88 / 432.68 |
| Coordinator contact seconds | 9.23 | 12.58 |
| Idle contact worker seconds | 142.01 | 144.85 |
| Booked contact lookup worker seconds | 0.089 | 0.190 |
| Native searches, coordinator / idle workers | 271 / 5,729 | 294 / 5,706 |
| Planner peak RSS / physical footprint (MiB) | 3,391 / 3,454 | 3,754 / 3,745 |
| Separate report audit (s) | 57.06 | 31.70 |

No search fell back. Against the previous parallel illumination run, idle
contact work fell from 3,873.34 to 142.01 worker seconds (27.3×), total
idle work from 4,939.91 to 454.67 worker seconds, and VM wall from 4,221.57
to 2,995.87 s (29.0%). For mixed, the previous parallel run crossed a host
sleep, so it gives no reliable timing comparison. The earlier serial-booked
build measured 3,930.61 idle contact worker seconds for the same mixed fleet,
with a different mix of concurrent jobs. Sampled booked replay accounted
for 2,837.46 / 3,080.18 worker seconds.

Both full runs used AC power with `caffeinate -is`, a six-hour deadline per
VM and an 11 GiB watchdog. Neither guard fired. The power logs recorded no
sleep during either run. Maximum watchdog gaps were 0.081 / 0.062 s and the
wall and monotonic clocks diverged by 0.040 / 0.029 s. Background processes
above 5% CPU were sampled every 30 s. Most samples showed none, with brief
peaks above one core. These single runs do not isolate every source of
wall-time variation.

### Ordered resource replay

The measurements in this subsection predate fused contact search.

The global feedback planner can run final battery assessments for booked
members alongside idle proofs. The coordinator partitions the pointing memo
once by spacecraft. Each worker gets one sampler shard, the matching boundary
search result if available, the prepared battery and just the requests and
pointing sessions used by that timeline. A completed job frees a worker slot
even when an earlier member is still running. Dispatch pauses at 128 buffered
results or 16 MiB of encoded results, plus at most one result per running
worker. Only the coordinator charges admission and publishes evidence, in
asset ID order. One worker uses the original sampler and counters directly.

Parallel booked replay requires compact feedback with a resource projector,
a single deterministic battery per assessed member and replay-safe pointing
sessions. Members missing a model or unable to start replay return unknown
inline without reserving battery work or disabling the other workers.
A missing contract, an active work or fleet account, or insufficient headroom
keeps booked assessments serial. Uncharged idle proofs can still run ahead.
For each cadence the compact grid admits at most the interval limit plus one
initial evaluation. Each input costs at most one orientation miss and one
battery step. The coordinator checks space for that worst case across all
members, including an inconclusive idle proof, and a second attempt for each
booked member. Admission also covers both endpoint checks per booking. If a
worker exits without a reply, the coordinator retries that row inline.
Slow workers have no per-job deadline. Only the accepted assessment contributes to report counts.

#### Full-demand repeats

Each time is the mean of two fresh production VMs in opposite build orders.
The baseline used serial booked replay with parallel idle proofs. Occupancy
is worker time divided by four times the final resource interval. Booked
durations pool both repeats and give the median, 95th percentile and maximum
in seconds. The serial timer ends at evidence retention. The parallel timer
covers the worker job, excluding coordinator projection and settlement.

| Fleet | Booked | Final resources (s), serial → parallel | VM (s), serial → parallel | Parallel occupancy | Booked seconds, serial → parallel |
|---|---:|---:|---:|---:|---|
| Illumination 16 | 16 | 219.90 → 51.24 | 441.42 → 280.73 | 98.7% | 14.51 / 14.95 / 15.04 → 12.64 / 13.27 / 13.49 |
| Mixed 16 | 15 | 226.19 → 50.95 | 621.10 → 433.14 | 92.8% | 15.20 / 15.51 / 15.60 → 12.30 / 14.45 / 14.80 |
| Illumination 64 | 61 | 914.31 → 186.59 | 1,277.14 → 552.44 | 97.9% | 15.03 / 15.17 / 15.20 → 12.18 / 13.32 / 13.91 |
| Mixed 64 | 63 | 773.33 → 193.77 | 1,303.57 → 756.57 | 98.1% | 12.55 / 12.69 / 12.84 → 12.10 / 13.80 / 14.27 |

In a separate 64-member control, counting finished results against the four
slots took 187.94 / 196.99 s for final resources. Deeper buffering made little
difference on these nearly all-booked prefixes. One control per design cannot
isolate a small improvement from run variation. The illumination workers
also spent less time per assessment than the serial coordinator, so the
stage speedup includes changes in per-job cost.

At 64, sampled replay accounted for 726.34 / 757.47 worker seconds on average.
Grid setup took 1.65 / 1.61 s and boundary lookup took 0.018 / 0.023 s.
A separate illumination run at 16 timed activity orientation including memo
hits at 0.089 s within 198.07 worker seconds of sampled replay. At 64 the
pointing partitions encoded to 155.2 / 120.7 MiB and took 0.42 / 0.30 s to
build and size. Projection took 0.30 / 0.21 s, with a largest encoded job
of 7.33 / 6.82 MiB. Evidence retention took under 1 ms per fleet. The timed
driver records worker start and stop times in `final_resource_workers`.

#### Full fleet

All 271 / 294 booked members ran on workers alongside 5,729 / 5,706 successful
idle proofs. No result needed retry or serial fallback. Both designs matched
the previous manifest hashes below, schedules, decisions, science and physical
digests, horizon and resource rows, and replay totals of 303,592,758 /
343,924,616. The smaller runs also matched their respective controls exactly.

| Measurement | Illumination | Mixed |
|---|---:|---:|
| Whole VM (s), serial booked → parallel | 6,221.17 → 4,221.57 | Inconclusive |
| Final resource phase (s), serial booked → parallel | 3,971.70 → 1,927.70 | Inconclusive |
| Booked / idle worker seconds | 2,723 / 4,940 | Inconclusive |
| Resource worker occupancy | 99.4% | Inconclusive |
| Peak buffered results / encoded bytes | 30 / 898,337 | 31 / 1,403,355 |
| Pointing partition / largest booked job (MiB encoded) | 227.0 / 6.5 | 201.0 / 6.8 |
| Planner peak RSS / footprint (MiB) | 3,513 / 3,503 | 3,208 / 3,264 |
| Separate audit peak RSS / footprint (MiB) | 3,472 / 3,463 | 4,012 / 4,134 |

The illumination watchdog clocks differed by 0.099 s over the run, with no
sample interval above 0.062 s. Background CPU usage was not logged. The mixed
watchdog showed a 1,003 s clock discontinuity and a spot check during replay
showed other processes using about two cores. Its report and memory figures
remain useful, but this run cannot establish the mixed speedup at scale.

Illumination took 866.46 s for discovery, 666.99 s for ordered scheduling,
101.86 s for transitions and 524.44 s for the final horizon. Of the 1,927.70 s
resource phase, partitioning took 0.71 s, projection 13.01 s and evidence
retention 0.023 s. Projection overlaps worker execution. Booked workers spent
2,715.89 s in sampled replay, 6.81 s building grids and 0.088 s retrieving
boundary searches. Final resources represented 45.7% of VM time in that build.

### Earlier measurements with serial booked replay

The rest of the timing comparison in this section documents the earlier
native path batching and idle-proof changes. Both builds assessed booked
members serially. The later of these builds supplies the full-scale baseline
for parallel booked replay above.

Each cell pair gives **illumination / mixed**. Start and exclusive elapsed
seconds come from successive phase boundaries relative to VM launch. Memory
columns give sampled maxima in MiB. Worker occupancy divides summed task
seconds by four times the interval. A dash means no separately measured pool
or no comparable projection. The audit runs in a separate VM with its own clock.

| Phase | Start (s) | Elapsed (s) | Worker s | Occupancy | RSS | Physical footprint | Earlier estimate (s) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Build inputs | 0.91 / 0.93 | 20.16 / 20.51 | — | — | 209 / 218 | 198 / 207 | 21 / 21 |
| Planner setup | 21.07 / 21.44 | 1.21 / 1.23 | — | — | 353 / 341 | 342 / 329 | — |
| Discovery including preparation | 22.28 / 22.67 | 859.77 / 488.35 | 3,044 / 1,437 | 88.5% / 73.6% | 751 / 481 | 740 / 470 | 894 / 498 |
| Ordered routes and proposals | 882.04 / 511.02 | 644.90 / 1,285.55 | — | — | 3,385 / 3,139 | 3,375 / 3,129 | 126,000 / 212,040¹ |
| Final transitions | 1,526.94 / 1,796.57 | 90.77 / 99.64 | — | — | 3,049 / 3,712 | 3,039 / 3,703 | — |
| Final horizon | 1,617.71 / 1,896.22 | 520.15 / 453.15 | — | — | 3,166 / 2,008 | 3,156 / 1,998 | 65 / 67 idle only |
| Final resources | 2,137.86 / 2,349.36 | 3,971.70 / 4,699.86 | 4,954 / 5,024 idle | 31.2% / 26.7% | 3,817 / 3,630 | 3,864 / 3,715 | ~1,920 combined idle² |
| Report head | 6,109.56 / 7,049.23 | 27.20 / 28.55 | — | — | 2,604 / 3,668 | 2,646 / 3,725 | 127 / 79 whole report |
| Opportunity shards and close | 6,136.76 / 7,077.78 | 84.14 / 35.19 | 331 / 135 | 98.3% / 95.8% | 1,050 / 931 | 1,089 / 986 | included above |
| **Whole VM** | 0 / 0 | **6,221.17 / 7,113.08** | — | — | **3,840 / 3,713** | **3,895 / 3,759** | — |
| Separate report audit | 0 / 0 | 57.45 / 31.20 | — | — | 3,515 / 4,145 | 3,506 / 4,136 | — |

Whole-VM figures include startup and shutdown and use OS high-water marks.
The publication timer inside the planner measured 110.44 / 62.86 s, excluding
the final cleanup in the table. Coordinator preparation waits of 16.86 / 29.00 s
overlapped discovery. The isolated native preparation estimate of 10.1 / 10.2 s
excluded pipeline contention and waiting for results. Ledger selection took
34.04 / 27.75 s within the ordered fold. The remaining 610.86 / 1,257.80 s
includes physical verification, partition reads and route management.

¹ Extending the busy first 16 members linearly ignores demand saturation.
After 63, 255, 999 and 1,999 routes the booking counts were respectively
2,104 / 1,718, 2,736 / 2,709, 2,855 / 2,822 and 2,864 / 2,858.
The last increases came at positions 1,341 / 3,358. Of 19,798 / 12,019
decisions, 3,992 / 3,555 reached physical verification. Each fleet verified
2,864 bookings of 20 s on 271 / 294 members, crediting 57,280 s (71.6%)
and leaving 22,720 s unmet. Only the first two IDs in lexical order,
`demo-1` and `demo-10`, formed a common prefix across 16, 64 and 6,000.
Their 96 / 57 bookings matched across sizes.

² The small dense-row estimates for idle members understate full-day costs.
Idle horizons took 487.54 / 423.78 s on checkpoint rows. Median time rose
from 10.8 / 11.2 ms to 23.38 / 22.67 ms with a long tail. Storage and fleet
size both changed, so this comparison cannot isolate the cause. Original
serial idle resources alone took 6,599 / 6,776 s. Full-day solar contact
searches dominate even when every reserve proof succeeds.

### What changed on the critical path

| Global phase (s) | Illumination before → after | Mixed before → after |
|---|---:|---:|
| Discovery | 863 → 860 | 496 → 488 |
| Ordered routes and proposals | ~680 → 645 | 1,332 → 1,286 |
| Final transitions, booked assets only | ~2,829 → 91 | 2,282 → 100 |
| Final horizon | 1,226 → 520 | 950 → 453 |
| Final resources | 9,849 → 3,972 | 10,976 → 4,700 |
| Whole VM | 15,573 → 6,221 | 16,118 → 7,113 |

The first illumination trace used the last shortlist to estimate the transition
boundary. Subsequent traces mark it directly. Global admission previously
disabled native fixed-hold batches even with the path library loaded. Reserving
whole ticks against the coordinator's replay allowance lets batches run,
returns unstarted work and leaves a scalar tail near the limit. The updated
runs executed 228,402,318 / 242,683,680 native path decisions and charged
5,307,388 / 5,150,853 scalar samples excluding probes. All 5,292,872 /
2,703,469 illumination searches used the native kernel.

Independent idle battery proofs ran ahead of the ordered resource sweep,
with up to three tasks alongside booked replay and four after the last booked
member. All 5,729 / 5,706 idle members passed both certificates. Each successful
single-battery proof costs one model evaluation at its original position in
both implementations. The workers cannot debit the budget. Failed or
inconclusive preparation falls back to serial assessment. Peak outstanding
tasks were four, peak buffered proof sizes were 143,627 / 189,979 encoded
bytes and no proofs were discarded or needed fallback.

Of the idle worker seconds, 3,891 / 3,931 went to searching three finite-Sun
contact functions across the day, 505 / 517 to grids and 558 / 576 to reserve
proofs. Request-window discovery does not supply these boundaries. Booked
resource assessments on the coordinator took 3,238 / 4,189 s before and
2,686 / 3,271 s after (9.9 / 11.1 s per booked member after). They shared
admission accounting, and completed idle proofs held worker slots until
consumption. The new pool above releases those slots on completion.

### Output and parity

Checkpoint files used 15,456,000 bytes per design. Opportunity partitions
used 2,980,227,678 / 1,192,933,071 bytes for 2,974,552 / 1,187,916 windows,
close to the 3.0 / 1.2 GB estimates. Logical retained peaks were
158,272,504 / 98,423,810 bytes. Gzip reports used 257,940,670 / 148,504,935
bytes, including 204,766,087 / 82,805,360 bytes of opportunity shards.
The 511 / 391 MB estimates scaled inline evidence from smaller, more
heavily booked fleets. Shared demand limits the growth of that evidence.

| Full demand | Bookings | Before → after VM seconds | Path evaluations before → after |
|---|---:|---:|---:|
| Illumination 16 | 706 | 633.995 → 436.174 | 13,298,878 → 13,364,419 |
| Mixed 16 | 480 | 825.254 → 603.945 | 11,912,518 → 11,912,519 |
| Illumination 64 | 2,076 | 2,007.051 → 1,253.281 and 1,999.581 → 1,265.871 | 50,307,684 → 50,438,756 |
| Mixed 64 | 1,692 | 2,017.037 → 1,286.473 and 2,028.847 → 1,333.657 | 49,419,001 → 49,457,707 |
| Illumination 6,000 | 2,864 | 15,573.094 → 6,221.172 | 233,725,934 → 233,857,006 |
| Mixed 6,000 | 2,864 | 16,118.207 → 7,113.084 | 247,949,914 → 247,949,917 |

At 64 the second pair ran in reverse order. At every size the audit matched
schedules, decisions, credited time, all member verdicts and certificate
evidence. The only changed payload field was
`attitude_planning.path_constraints.rule_evaluation_count`. Normalizing it
and the resulting footer digest yielded identical decompressed heads and
identical manifests after excluding the derived head size and hashes. All
shard descriptors matched. Batch cache rotations lost some scalar reuse
(at most 0.493% extra charges). No flagged chunks or returned suffixes
occurred here. The total replay increase exactly equalled the path increase,
reaching 303,592,758 / 343,924,616 evaluations. A cap between the two totals
can affect admission.

The updated report manifest SHA-256 values are
`90cea7b0edf01682cd01dbcca56440e2fa8ce14b14501ef9c590a629fd7502d4`
and `9e6fb8c705f5bbf6e5320d18d56361f8f4b2d7be6ec85141b6236d9228dbce6e`.

### Reproducing a complete day

From the repository root build the release libraries and use fresh report
and journal paths. Repeat with `--design mixed`. The publication-only option
defers the report audit to a separate VM.

```sh
packages/orbital_astro/native/j2_batch/build
packages/orbital_reflector/native/illumination/build
packages/orbital_mission_analysis/native/platform/build
(cd packages/orbital_mission_reference && MIX_ENV=prod mix compile)
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6000 \
  --design illumination --admission "$ADMISSION" --time-blocks --certified-interiors \
  --demand-seconds 40 --anchor-step-s 30 --coarse-scan-s 30 \
  --verification-budget 40000000000 --timeout-s 21700 \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination \
  --platform-nif packages/orbital_mission_analysis/native/platform/target/release/liborbital_platform \
  --prepare-nif packages/orbital_astro/native/j2_batch/target/release/liborbital_j2_batch \
  --report-stream "$REPORT" --partitioned-report --publication-only --journal "$JOURNAL"
```

Use this JSON file for `$ADMISSION`. The mission allowance is 6,000 times
the per-member limit. Doubling observed per-member maxima of about 510 kB
and 2.8 million callbacks across the fleet and rounding up gives 8 GiB of
opportunity disk and 40 billion evaluations for replay and each subsystem.
The result and checkpoint caps retain the existing fixed bounds. Retained
external-term bytes and gzip bytes have separate conservative allowances.

```json
{
  "workers": 4,
  "mission_work": 18000000000,
  "spacecraft_work": 3000000,
  "batch_work": 3000000,
  "result_bytes": 33554432,
  "retained_bytes": 2147483648,
  "spool_bytes": 536870912,
  "opportunity_spool_bytes": 8589934592,
  "replay_evaluations": 40000000000,
  "output_bytes": 4294967296
}
```

The measurements used an **external** watchdog in addition to the command
above, one heavy run at a time. It terminated runs at six hours with 60 s
grace. For both planner and audit it polled macOS `proc_pid_rusage` V4 at
about 20 Hz and killed the VM at 11 GiB of RSS or physical footprint, leaving
1 GiB of margin below 12 GiB. This sampled guard can miss brief spikes.
Lifetime footprint and `/usr/bin/time -l` independently checked peaks.
Neither limit tripped. The journal records phase changes, route progress
and 30 s samples. Tracing raised illumination-16 wall time from 627.042 to
633.995 s (+1.11%, one pair) with identical report hashes. Sampled BEAM
totals peaked at 3,507,131,673 / 3,326,883,840 bytes. The difference from
process footprint remains unattributed because the peaks need not coincide
and the measures account for memory differently.

## Short screening experiments

From the package directory, run one size per VM. Append `--screen` for the optimized planner. On macOS, `/usr/bin/time -l` reports peak RSS in bytes.

```sh
/usr/bin/time -l env MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 100
/usr/bin/time -l env MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 100 --screen
```

For a saved reference study, use `mix orbital.mission.attitude --study study.json --output-dir results --screen-pairs`. The flag selects compact refined evidence. The library equivalent is `Attitude.Reference.run!(mission, study, include_samples: false, refined_screen: true)`.

## Exclusion rule

For built-in surface imaging and illumination, eligibility requires positive elevation. In Earth-fixed coordinates a necessary condition is that the spacecraft position projected onto the target's unit surface normal exceeds the projection of the geodetic site position onto that normal. The planner bounds this projection over *every* anchor interval overlapping the request.

At fixed latitude and longitude the geodetic normal `u` stays fixed and the
site position is `g(h) = g(0) + h u`. Raising the site by one kilometre
raises the projection threshold by one kilometre, shrinking the region
above its local horizontal. Negative heights expand it. The tree uses the
smallest indexed threshold to prune whole branches and tests each remaining
site against its own threshold. No extra height allowance is needed. This
model omits horizon dip, terrain masking and atmospheric refraction.

For a partial fixed-anchor RK4 step of duration at most `h`, starting at velocity `v`, the stage and output positions fit within `h (|v| + h A)` of the anchor when this ball lies wholly outside the reference radius `R`. The bound follows stage by stage from the four RK4 derivatives and the positive integration weights. Outside `R` the implemented acceleration has norm at most `A = μ/R² (1 + 6 |J2|)`: the absolute component multipliers in the J2 correction are at most four. The implementation adds outward numerical slack. It includes the stored endpoint independently.

The planner groups up to 16 intervals into one enclosing ball. It inflates the ball by the motion of its center under Earth rotation using the largest absolute slope across the campaign table's piecewise-linear angle segments. For each overlapping ball it evaluates an upper bound on the horizon numerator. Only a strictly negative upper bound across all overlapping balls excludes a pair. A possible, grazing or uncertain interval sends the whole pair through the original event search, endpoint checks and physical planner. Proofs are bound to the exact J2 sampler and scene. They concern the implemented numerical trajectory and site visibility model. Discovery screens target visibility. The separate reflected-beam exclusion rule is evaluated during path verification.

Each excluded pair records the method, number of blocks, upper bound in km, and zero event-search evaluations. Other constraints can remain unexamined on a geographically excluded pair. Full diagnostics and caller-supplied state samplers retain the original search path.

## Admission and measurement

The exhaustive planner caps sampled evaluations at three million. Its compact screened
counterpart can exclude certified pairs before charging their grids. For a disk-backed,
indexed reference run, pass an explicit envelope to
`Orbital.MissionReference.Attitude.Reference.run_profiled/3`:

```elixir
alias Orbital.MissionReference.Attitude.Reference

budget = %Orbital.MissionAnalysis.Admission{
  workers: 4, mission_work: 18_000_000_000, spacecraft_work: 3_000_000,
  batch_work: 3_000_000, result_bytes: 33_554_432, retained_bytes: 1_073_741_824,
  spool_bytes: 536_870_912, opportunity_spool_bytes: 51_539_607_552,
  replay_evaluations: 100_000_000, output_bytes: 4_294_967_296
}

Reference.run_profiled(mission, study,
  refined_screen: true, include_samples: false, discovery_sink: :summary,
  time_blocks: true, admission: budget)
```

Set at least one of `mission_work` and `spacecraft_work`. Both count candidate grid samples.
For typed admission, a short-lived supervised task on the reference host propagates
one spacecraft when its worker slot opens. The first spacecraft receives a discovery grant before the next trajectory starts.
The slot stays occupied until all its results have been consumed, bounding prepared
spacecraft ahead of consumption by the worker count. Disk blocks remain available for
global scheduling and replay. Remote workers receive a portable copy of their own shard.
For small fleets, a task on each discovery node builds the screen from the projected
anchors and hands the finished bounds to the worker.
The original fleet size determines whether the spool stores dense blocks or checkpoints.
A worker prepares its spacecraft's sampler once, estimates each surviving request, then packs
consecutive requests up to `batch_work`. An entire spacecraft is one batch for a discovery
callback. The coordinator reserves work in manifest order. Each grant permits one batch
result. Workers share a pool of `workers × prefetch_batches` grants. The depth defaults
to 2 and accepts 1–64. Each occupied worker receives a first grant, then the coordinator
distributes spare grants in rounds following slot order. Consuming an ordered result
releases its grant. Legacy work budgets grant every admitted batch of a spacecraft
together, preserving their existing concurrency. Errors and successful results follow input order within each
budget. The integer and per-spacecraft `sparse_grid_budget` options retain their legacy
limits. Explicit legacy work budgets can reject after earlier searches have run.

| Limit | Accounting unit and scope |
| --- | --- |
| `result_bytes` | ETF size of one worker payload (asset ID, rows and packed session map), checked as each pair is added. The encoded whole-asset callback payload must also fit. |
| `retained_bytes` | Peak uncompressed opportunity data admitted on the coordinator. Global shared-demand routing charges the directory and request metadata, one asset’s routing data, selected IDs and proposed rows and sessions, and each decoded publication batch. Other scheduling policies that require every opportunity charge their materialized inputs. The bounded verified scheduler charges uncommitted spacecraft. |
| `spool_bytes` | Actual bytes of trajectory blocks across all spacecraft. The preparer charges each encoded block before writing in manifest order. An undersized spool reports the first byte beyond its limit, independent of writer order. |
| `opportunity_spool_bytes` | Actual framed bytes written to the coordinator’s opportunity spool, including its routing index and packed sessions. The first byte beyond the limit rejects the write. |
| `replay_evaluations` | Uncached attitude, resource-step, path-rule and endpoint callbacks, including failed scheduling trials. Subsystem limits also apply. |
| `output_bytes` | Separate ceilings for cumulative callback payloads and the complete final report, including reference configuration. Callbacks and assembled reports use uncompressed ETF. A final report sink charges each write, including framing, in the bytes delivered to the writer. With gzip the charge is compressed bytes. |

The coordinator can hold up to `workers × prefetch_batches × result_bytes` of outstanding result payloads
in addition to its retained allowance. ETF is an accounting representation. Heap sharing,
working memory for a single event search, indexes, control messages, verification and report
assembly affect actual process RSS. The driver samples child VM RSS once per second when
`--rss-limit-mib` is set, kills a run on a sampled breach and checks the OS peak at exit.

`{:error, {:admission_rejected, rejection}}` identifies the budget, scope, unit, required
amount, limit, stage and corrective action. The `:preflight` stage covers preparation of the affected spacecraft, including its spool writes. Earlier spacecraft may already have entered discovery. Independent budgets can fail at different ordered stage boundaries. The `:discovery` stage
covers candidate, result and retention limits. The `:replay` stage covers numerical
callbacks, and `:output` covers publication. Reference site tables accept the same
fields as inline targets. Use a top-level `sites` list and a request's `site_id` in place
of its inline `target`. Site IDs must be unique and every reference must resolve.
`--requests-per-site` creates separately identified requests with staggered opening times.
The default single request preserves the historical fixture.

The production attitude task accepts `--stream-evidence --admission FILE` and reads its
worker count from the budget. Staged evidence is removed on a budget rejection.
The timed driver accepts a JSON object with the same budget fields via `--admission FILE`.
Use the worker count declared in the envelope and omit the legacy grid-budget option.
On the pipelined route, `preparation_ms` measures setup before the planner starts.
`trajectory_preparation_ms` sums the time the coordinator waits for ordered trajectory
preparation inside discovery. `max_spacecraft_preparation_ms` is the longest such operation.
Screen construction runs within the discovery worker timing.
`first_grant_ms` and `first_result_ms` measure the first grant and first consumed
result from entry into the profiled reference run. `peak_prepared_outstanding`
counts occupied discovery slots, including a slot waiting for its final result to
be consumed. The profiled result also reports grid samples, actual
spool and retained charges, replay callbacks and output sizes. Worker millisecond counters
sum observations across parallel workers. The earlier measurements below used the
admission controls available at the time.

### Publishing a final report

Pass a synchronous `report_sink` alongside `discovery_sink: :summary` to keep certified
discovery and its request batching. A writer receives JSON Lines iodata and acknowledges
each write with `:ok`. Use `{:gzip, writer}` for gzip level 1. Each output charge precedes
its write. The callback's return supplies backpressure. Shared-demand scheduling reads spacecraft partitions in asset-ID order, then publishes opportunity rows in discovery order. An assembled report and the optional reconstruction step each materialize the output tables.

The first record identifies `mission_report_stream.v2` and declares whether
activities and decisions reference window evidence. Metadata records carry
a key path and a dictionary-encoded value. Large containers start with a
container declaration. Map chunks merge sibling keys at that path and list
chunks carry a zero-based offset. The writer targets 128 KiB of Erlang
external size per chunk. A scalar or one table row is indivisible. Table
records identify the table and encode one row. Linked decisions and
activities use `opportunity_id` to refer to the corresponding window.
The trailer records all three counts, expanded weight and SHA-256 over
all preceding uncompressed lines including newlines.

`Orbital.MissionAnalysis.ReportStream.read!(path)` reconstructs the same
logical report as the assembled API. It checks the canonical SHA-256 of
the expanded source study against `evidence_replay.study_sha256` when
available, and verifies the path-policy descriptions in assumptions and
planning against the header's `policy_sha256`. The input language and
planner lookups are unchanged. The hasher streams the sorted objects
leading to request bindings. It caches canonical JSON for up to 32
distinct binding maps of at most 128 KiB each. Uncached maps produce the
same bytes with repeated encoding work.

#### Dictionary records

Each stream and each opportunity shard starts with empty dictionaries.
Scalars are JSON literals. An array is `[-1, ...elements]`. An object is
`[shape, ...values]` with values in sorted key order. A shape is a literal
list of unique UTF-8 keys in byte order on first use and a zero-based
integer thereafter. Intern literal shapes in encounter order while both
limits allow it, up to 4,096 shapes and 2 MiB of shape weight. Over-limit
shapes stay literal.

For scalar maps of at least 16 entries the writer also tries
`[-3, shape, default, index, replacement, ...]` when one value covers at
least half the keys. The most frequent value wins with a deterministic
JSON tie break. Override indexes strictly increase from zero or above.
The shorter encoding wins, preferring the ordinary object on ties. A
request absent from the shape remains absent. For example, a fleet of
identical mode maps shares one request shape and one default. A variant
can reuse that shape and override only the affected request positions.

A reference `[-2, slot]` resolves a previously completed container. Assign
slots in postorder, visiting object values in shape order and arrays in
list order. References do not allocate slots. A scalar weighs one plus
its UTF-8 byte length for strings, or one for other scalars. A container
weighs one plus the weights of its keys and values. A shape weighs one
plus its keys. The reader limits each payload to 16 MiB of expanded
weight, including the full weight of each reference, and checks file
totals independently of the checksums.

| Dictionary | Eligible containers | First slot | Entries | Weight budget |
| --- | --- | ---: | ---: | ---: |
| Wide | Maps with at least 256 keys weighing at most 262,144 | 32,768 | 256 | 2 MiB |
| Ordinary | Other containers weighing 80 through 4,096 | 0 | 32,768 | 8 MiB |

Before an insertion that would exceed either bound, clear that dictionary
and restart at its first slot. This keeps wide request maps available
across unrelated evidence rows. The limits bound retained dictionary
content. Weight counts logical content. Actual process memory also includes map,
list and binary storage. A single row or block entry above the 16 MiB
weight limit fails publication with an expanded-frame error. Encoded
nesting is limited to 128 levels. The reader checks the counts of every
block section against the trailer and rejects duplicate or missing list
positions when assembling the report.

The attitude CLI's `--stream-evidence` writes the final report and the discovery/verification
sidecar under unique names. It stages each file with a `.partial` suffix, closes it before
rename and publishes `report.json` last. The manifest identifies the report stream, byte
count, row counts and digest. Handled failures remove staged files. A hard interruption can
leave a partial file or a complete file without a published manifest.

#### Shared-demand windows and replay

Global shared-demand reports with event search publish one summary per
opportunity. Each summary carries `id`, `asset_id`, `request_id`, `activity_type`,
`starts_at_s`, `ends_at_s`, `sample_count`, `entry_margin_s`, `exit_margin_s`,
`disposition`, `evidence_sha256` and, when applicable, `activity_segment`.
Times use the report epoch and scale. Bounds already include the mission
margins. The four dispositions are

| Disposition | Scheduling result | Inline `window_evidence` |
| --- | --- | --- |
| `outside_route` | Route selection omitted the window | No |
| `shortlisted_refused` | Ledger feedback refused it on static budget or incoming screening | No |
| `proposed` | Proposed for verification and rejected | Yes |
| `booked` | Returned as an activity | Yes |

Without ledger feedback every shortlisted window counts as proposed. Real
decisions include screen and static refusals. Wire counts exclude the
implicit `outside_shared_demand_route` decisions. The collecting reader
appends them in discovery order, then resolves each `opportunity_evidence`
link to the inline window or to an object with `on_demand: true` and
`evidence_sha256`. Assembled reports use the same representation.

The `sha256:orbital-canonical-json-v1` digest is lowercase hexadecimal
SHA-256 over the complete projected source window. For a segment this is
the original physical window. The input includes sample counts and
endpoint checks, with no row wrapper or trailing newline.
`Orbital.MissionAnalysis.WindowEvidence.digest/1` applies
`ReportData.encode/1` and `Orbital.Artifact.Encoding.content_digest/1`.
Keys sort by bytes, arrays keep their order, null is JSON null, and OTP
JSON scalars preserve integers versus floats. Hash a decoded inline window
the same way. This is the repository's canonical JSON scheme.

For admitted shared demand, pass `report_sink: {:directory, path}` with
a **new** directory path. The writer creates these files.

* `head.jsonl.gz` uses the single-stream framing with metadata, real
  decisions, activities and an empty opportunity table. Evidence blocks
  group activities, decisions, transitions, standby certificates, horizon
  coverage, resource results and solar diagnostics by spacecraft, including
  spacecraft with no opportunities. Each block starts fresh dictionaries
  and contains triples of section, original list ordinal or asset ID, and
  value. Blocks target 4 MiB of input external size and keep individual
  entries intact. Workers encode one bounded batch at a time. The writer
  emits blocks in order and the reader restores original list positions.
* Each nonempty spacecraft partition produces one
  `opportunities-N.jsonl.gz`, starting at zero. Each line is one dictionary-encoded
  summary. Shards follow input spacecraft order, with discovery order
  within each shard. Each worker opens its own scratch reader. The
  worker count and space for simultaneously decoded frames limit
  concurrency.
* `manifest.json` is renamed into place last. Its format is
  `mission_report_directory.v2`. It records the order, evidence scheme,
  replay provenance, aggregate wire row counts, head descriptor and ordered
  shard descriptors. Each shard descriptor records spacecraft ID, filename,
  row count, expanded weight, compressed bytes and SHA-256 over all uncompressed lines
  including newlines. The head digest excludes its trailer. The manifest
  digest covers the canonical object excluding its own `sha256` field.
  The returned descriptor counts all files including the manifest against
  the final output budget. An interrupted directory without a manifest is
  incomplete. Use a fresh path for a retry.

`ReportStream.read!(path)` accepts either the directory or a single stream.
For a directory, `ReportStream.reduce_opportunities!/3` checks the head,
ordered shards, sizes, counts, SHA-256 and gzip trailers without retaining
all the rows. Only use its result after the fold succeeds. Checksums detect
corruption. Authenticate the manifest separately if the storage is untrusted.

Keep the original mission, study, catalog snapshot if used, discovery
options, environment and software build. The reference adapter records
input and environment fingerprints, grid controls, architecture and native
preparation and search counts under `evidence_replay`. These diagnostics
help explain a mismatch. Reproduction across platforms is unverified.
For an admitted summary run, recover a window as follows.

```elixir
alias Orbital.MissionAnalysis.ReportStream
alias Orbital.MissionReference.Attitude.Reference

rows = ReportStream.reduce_opportunities!(path, [], fn row, found ->
  if row["id"] == wanted_id, do: [row | found], else: found
end)
[summary] = rows
manifest = Path.join(path, "manifest.json") |> File.read!() |> :json.decode()
windows = Reference.window_evidence!(mission, study, options, manifest["evidence_replay"], rows)
window = Map.fetch!(windows, wanted_id)
```

Batch lookups to share preparation. Replay checks the mission, study and
controls before preparation and the environment fingerprint once the
reference context is available. It resolves the original fleet
and checkpoint policy, propagates only the selected spacecraft, and repeats
indexed discovery with the full request set and original batch policy. It
stops before scheduling, checks the pair, bounds and digest, and raises on
a missing or mismatched window. Internal partition files expire with the run.
The bounded verified planner has no opportunity table. The CLI's separate
detailed discovery sidecar still contains full pair diagnostics.

#### Fleet-day publication measurements

The dictionary stream reduced the 64-member illumination report to
**19.14 MB** and the mixed report to **15.29 MB**, counting all decompressed
files and the manifest. That is **14.87×** and **10.80×** smaller than the
284.7 MB and 165.2 MB full-window reports. These ratios measure a lossless
change of representation. The reconstructed reports still contain 67.21 MB
and 55.54 MB of canonical JSON respectively.

The four controls used revision `bcbb95de0` on an eight-core Apple M1 Pro
with OTP 29 and Elixir 1.20.4. Each pair used the same 24-hour twilight
fixture, native kernels, four workers, 2,000 sites, 2,084 requests and
40 s per active site. All sites were active at 16 members and 250 at 64.
Use the [run commands below](#reproducing-publication-measurements).
Here v1 means the directory with compact windows and expanded metadata.
The last column uses the older full-window baseline in the historical
table. MB and GB are decimal.

| Fleet | Windows | Inline | Logical MB | Plain MB, v1 → v2 | Wire MB, v1 → v2 | Reduction from full windows |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Illumination 16 | 8,131 | 914 | 77.49 | 77.47 → 28.48 | 10.96 → 7.90 | 4.23× |
| Mixed 16 | 4,173 | 656 | 58.02 | 61.48 → 19.68 | 8.44 → 5.43 | 4.18× |
| Illumination 64 | 31,381 | 351 | 67.21 | 95.80 → 19.14 | 8.65 → 5.56 | 14.87× |
| Mixed 64 | 12,987 | 320 | 55.54 | 89.72 → 15.29 | 7.48 → 4.33 | 10.80× |

The final v2 writer republished the saved head and summary rows. All four
complete assembled reports matched v1 by canonical SHA-256, including
the expanded study and both path-policy echoes. All 56,672 summaries
matched in order and content. Each inline source window also matched
its canonical digest. Schedules, decision outcomes, physical evidence,
asset verdicts, requests, balances, bookings and credited service matched.
The timed driver's post-run audit now uses the checked reader and
`RefinedFleetDigest.physics/1` over the reconstructed planning section.
The earlier hash of encoded physical frames depends on framing.

**End-to-end measurements.** These are individual full planner runs.
Head time is the interval from publication start to shard dispatch,
including finalization and parallel evidence encoding. The full runs
preceded the final cache-limit reduction and extra trailer counts. Those
changes and re-encoding already projected rows shifted the reported
plain sizes by at most 0.13 MB. The paired replay below measures the
final format. Process wall includes startup and excludes the separate
audit. Publication share uses planner wall. The wall-time variation
exceeds the publication savings, so these runs establish no planner
speedup.

| Fleet | Process wall s | Publication s | Head s | Publication share | Bookings | Credited s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Illumination 16 | 642.7 → 625.5 | 1.555 → 1.118 | 1.270 → 0.836 | 0.242% → 0.179% | 706 | 14,120 |
| Mixed 16 | 830.1 → 813.2 | 1.022 → 0.733 | 0.871 → 0.578 | 0.123% → 0.090% | 480 | 9,600 |
| Illumination 64 | 1118.9 → 1124.8 | 2.483 → 1.444 | 1.554 → 0.525 | 0.222% → 0.129% | 295 | 5,900 |
| Mixed 64 | 1532.2 → 1503.4 | 1.943 → 0.968 | 1.549 → 0.521 | 0.127% → 0.064% | 287 | 5,740 |

**Paired writer cost.** Each control replayed the same decoded v1 head
and the same per-spacecraft summary rows from memory. Both writers used
the actual gzip sinks, manifest, checksums and output counter. This
excludes discovery, source-window hashing, scratch reads and reference
adapter finalization. Times are independent medians of three writes.
The head average divides by the number of logical top-level sections
excluding opportunities. Shard wall time divided by window count is
throughput with four writers. Positional packing costs extra per summary,
but savings on the head reduced total publication time in all four cases.
One and four workers produced identical directory checksums at 64.

| Fleet | Head ms | Shards ms | Manifest and other ms | Total ms | µs/head section | µs/summary |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Illumination 16 | 1165.5 → 741.1 | 40.6 → 53.8 | 0.399 → 0.410 | 1205.0 → 795.4 | 58,276 → 37,057 | 4.99 → 6.62 |
| Mixed 16 | 860.7 → 589.4 | 27.9 → 39.2 | 0.365 → 0.443 | 888.9 → 628.9 | 43,034 → 29,468 | 6.68 → 9.40 |
| Illumination 64 | 1487.0 → 609.1 | 62.0 → 78.7 | 0.468 → 0.474 | 1553.2 → 688.2 | 74,350 → 30,453 | 1.98 → 2.51 |
| Mixed 64 | 1503.6 → 678.2 | 36.6 → 47.5 | 0.446 → 0.583 | 1540.9 → 722.0 | 75,180 → 33,909 | 2.82 → 3.66 |

**Memory.** The table gives resident MiB. Publication shows first / peak
samples of the third paired run at about 40 ms intervals, including the
prepared inputs and pages retained from previous writes. Sampling can miss
brief peaks. Fold and read are maximum RSS in separate fresh VMs measured
by `/usr/bin/time -l`. Folding retains dictionaries and decodes a block
at a time, increasing its peak. Full reads benefit from shared terms.
In the full planner, one-second peak RSS through publication was
749 → 861 MiB for illumination 64 and 738 → 742 MiB for mixed 64.
All four peaks occurred during physical verification, before publication.
The 112 MiB illumination difference reflects variation between planner
runs. In the paired publication control with the same inputs, the
illumination peak fell from 710 to 596 MiB.

| Fleet | Publication first / peak | Opportunity fold | Full read |
| --- | ---: | ---: | ---: |
| Illumination 64 | 359 / 710 → 415 / 596 | 101 → 170 | 856 → 327 |
| Mixed 64 | 386 / 679 → 458 / 633 | 100 → 179 | 891 → 325 |
| Illumination 16 | 576 / 958 → 492 / 654 | 102 → 191 | 1205 → 462 |

The largest ordinary cache observed at the end of a 64-member evidence
block weighed 4.40 million units. The largest sampled shard cache weighed
0.70 million. Both fit the 8 MiB generation. The separate wide-map cache
used about 120,000 units in each head against its 2 MiB limit. A smaller
candidate range also improved reuse. A pilot on a mixed head retained
containers up to 256 KiB and produced 13.50 MB. Limiting ordinary candidates
to 80–4,096 units reduced premature resets and produced 11.15 MB before
parallel blocking.

**Where the bytes went.** The three activity-mode echoes alone occupied
51.97 MB at 64. Each contained 133,376 explicit bindings. The v1 splitter
repeated a full path on nearly every binding. Batching reduced the mixed
report to 48.40 MB, shapes to 25.63 MB, defaults to 20.42 MB, and
references to 15.29 MB. The corresponding illumination sizes were
54.42, 29.23, 24.03 and 19.14 MB. Repeated physical checks and solar
diagnostics account for much of the saving from references.

<details>
<summary>Section sizes and cumulative effects of each encoding step (MB)</summary>

Logical sizes count canonical values after restoring skipped decisions
and inline links. The plain columns count framed records. Batched uses
the v2 chunk and block layout with ordinary JSON values. Each following
column adds one dictionary feature. Block entries are charged to their
original section, with common framing in Other. The gzip columns
recompress each section separately at level 1, so they do not sum to
the directory size. Totals above use actual on-disk bytes.


**Illumination 16**

| Section | Logical | v1 | Batched | Shapes | Defaults | v2 | Gzip, v1 → v2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Study | 0.98 | 4.47 | 0.98 | 0.46 | 0.03 | 0.01 | 0.12 → 0.00 |
| Assumptions | 0.98 | 4.27 | 0.98 | 0.50 | 0.06 | 0.05 | 0.12 → 0.01 |
| Attitude planning | 17.18 | 21.28 | 17.20 | 9.32 | 8.88 | 6.51 | 2.57 → 1.56 |
| Activities | 14.35 | 10.07 | 10.07 | 6.49 | 6.49 | 6.35 | 2.76 → 2.49 |
| Decisions | 32.62 | 25.79 | 25.74 | 13.56 | 13.56 | 9.98 | 3.52 → 2.32 |
| Solar diagnostics | 0.32 | 0.33 | 0.32 | 0.17 | 0.17 | 0.06 | 0.05 → 0.01 |
| Requests | 1.50 | 1.57 | 1.50 | 0.67 | 0.67 | 0.41 | 0.09 → 0.06 |
| Mission | 0.92 | 1.04 | 0.92 | 0.28 | 0.28 | 0.26 | 0.07 → 0.04 |
| Windows | 8.49 | 8.49 | 8.49 | 4.81 | 4.81 | 4.78 | 1.61 → 1.36 |
| Other and framing | 0.16 | 0.16 | 0.16 | 0.08 | 0.08 | 0.07 | 0.03 → 0.02 |

**Mixed 16**

| Section | Logical | v1 | Batched | Shapes | Defaults | v2 | Gzip, v1 → v2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Study | 0.98 | 4.47 | 0.98 | 0.46 | 0.03 | 0.01 | 0.12 → 0.00 |
| Assumptions | 0.98 | 4.27 | 0.98 | 0.50 | 0.06 | 0.05 | 0.12 → 0.01 |
| Attitude planning | 12.56 | 16.38 | 12.57 | 6.79 | 6.35 | 4.51 | 1.89 → 1.07 |
| Activities | 9.64 | 6.84 | 6.84 | 4.41 | 4.41 | 4.32 | 1.86 → 1.69 |
| Decisions | 25.52 | 20.98 | 20.95 | 11.05 | 11.05 | 7.04 | 3.18 → 1.67 |
| Solar diagnostics | 0.47 | 0.47 | 0.47 | 0.24 | 0.24 | 0.08 | 0.08 → 0.02 |
| Requests | 1.46 | 1.53 | 1.46 | 0.64 | 0.64 | 0.38 | 0.09 → 0.05 |
| Mission | 0.92 | 1.04 | 0.92 | 0.28 | 0.28 | 0.26 | 0.07 → 0.04 |
| Windows | 5.35 | 5.35 | 5.35 | 3.03 | 3.03 | 2.98 | 1.00 → 0.84 |
| Other and framing | 0.15 | 0.15 | 0.15 | 0.07 | 0.07 | 0.06 | 0.03 → 0.02 |

**Illumination 64**

| Section | Logical | v1 | Batched | Shapes | Defaults | v2 | Gzip, v1 → v2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Study | 3.90 | 17.92 | 3.91 | 1.84 | 0.11 | 0.03 | 0.49 → 0.00 |
| Assumptions | 3.92 | 17.14 | 3.93 | 1.89 | 0.15 | 0.11 | 0.47 → 0.02 |
| Attitude planning | 14.86 | 28.81 | 14.87 | 7.94 | 6.20 | 3.93 | 2.12 → 0.92 |
| Activities | 5.99 | 4.20 | 4.20 | 2.70 | 2.70 | 2.64 | 1.15 → 1.04 |
| Decisions | 21.37 | 10.34 | 10.33 | 5.40 | 5.40 | 3.90 | 1.31 → 0.90 |
| Solar diagnostics | 1.32 | 1.32 | 1.32 | 0.68 | 0.68 | 0.06 | 0.20 → 0.01 |
| Requests | 1.38 | 1.45 | 1.38 | 0.60 | 0.60 | 0.34 | 0.07 → 0.04 |
| Mission | 0.95 | 1.07 | 0.95 | 0.31 | 0.31 | 0.28 | 0.07 → 0.05 |
| Windows | 13.37 | 13.37 | 13.37 | 7.80 | 7.80 | 7.79 | 2.71 → 2.47 |
| Other and framing | 0.15 | 0.16 | 0.16 | 0.08 | 0.07 | 0.06 | 0.03 → 0.02 |

**Mixed 64**

| Section | Logical | v1 | Batched | Shapes | Defaults | v2 | Gzip, v1 → v2 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Study | 3.90 | 17.92 | 3.91 | 1.84 | 0.11 | 0.03 | 0.49 → 0.01 |
| Assumptions | 3.92 | 17.14 | 3.93 | 1.89 | 0.15 | 0.11 | 0.47 → 0.02 |
| Attitude planning | 16.06 | 29.97 | 16.08 | 8.55 | 6.81 | 4.59 | 2.41 → 1.11 |
| Activities | 5.75 | 4.08 | 4.08 | 2.63 | 2.63 | 2.57 | 1.12 → 1.01 |
| Decisions | 14.70 | 9.20 | 9.20 | 4.81 | 4.81 | 3.38 | 1.12 → 0.77 |
| Solar diagnostics | 2.23 | 2.23 | 2.23 | 1.13 | 1.13 | 0.15 | 0.36 → 0.03 |
| Requests | 1.37 | 1.44 | 1.37 | 0.60 | 0.60 | 0.33 | 0.07 → 0.04 |
| Mission | 0.95 | 1.07 | 0.95 | 0.30 | 0.30 | 0.28 | 0.07 → 0.05 |
| Windows | 6.51 | 6.51 | 6.51 | 3.81 | 3.81 | 3.80 | 1.31 → 1.18 |
| Other and framing | 0.14 | 0.16 | 0.16 | 0.08 | 0.07 | 0.06 | 0.03 → 0.02 |

</details>

See the [complete fleet days](#complete-fleet-days-at-6000-spacecraft) for measured head and shard costs.

#### Historical full-window and compact-window controls

These are production observations on an eight-core Apple M1 Pro with
Elixir 1.20.4 and OTP 29. Each row compares one full-window gzip stream
with a compact directory for the same global plan. Both used four workers,
2,000 twilight sites, 24 hours and native preparation, discovery and path
checks. The 16-member cases used full demand. The 64-member cases used
250 active sites, retaining all 2,084 request segments for discovery.
The bounded planner does not publish this table.

With the original v1 metadata, the opportunity
portion shrank 15.12× and 12.57×. The complete uncompressed reports shrank
2.97× and 1.84×, respectively. In mixed, even discarding every opportunity
and implicit skip would leave 83.18 MB of the original 165.15 MB.
The complete gzip ratios were 4.45× and 2.60×.

| Design and size | Windows | Proposed incl. booked | Booked | Old bytes per row / evidence only | Opportunity MB before → after | Complete plain MB before → after | Complete gzip MB before → after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Illumination 16 | 8,131 | 914 | 706 | 6,244 / 5,998 | 51.43 → 8.49 | 120.41 → 77.47 | 17.73 → 10.96 |
| Mixed 16 | 4,173 | 656 | 480 | 6,167 / 5,921 | 26.13 → 5.35 | 82.25 → 61.48 | 11.71 → 8.44 |
| Illumination 64 | 31,381 | 351 | 295 | 6,252 / 6,004 | 202.33 → 13.39 | 284.69 → 95.75 | 38.47 → 8.64 |
| Mixed 64 | 12,987 | 320 | 287 | 6,119 / 5,873 | 81.97 → 6.52 | 165.15 → 89.70 | 19.46 → 7.47 |

MB and GB are decimal. Old row bytes include JSONL framing. Evidence-only
bytes measure the nested JSON object. Old opportunity totals include skip
records. New totals subtract the old non-opportunity, non-skip bytes from
the entire new plain report, charging all new framing, manifest, provenance,
summaries and inline evidence. Plain totals count decompressed files plus
the manifest. Gzip totals include every file on disk.

| Design and size | Publication s before → after | Planner wall s before → after | Publication share before → after | Process wall s before → after |
| --- | ---: | ---: | ---: | ---: |
| Illumination 16 | 2.344 → 1.306 | 625.4 → 655.1 | 0.375% → 0.199% | 626.4 → 656.2 |
| Mixed 16 | 1.447 → 1.028 | 860.1 → 837.7 | 0.168% → 0.123% | 861.1 → 838.8 |
| Illumination 64 | 5.807* → 2.485 | 1,554.5* → 1,501.1 | 0.374%* → 0.166% | 1,555.7* → 1,502.4 |
| Mixed 64 | 3.146 → 1.932 | 1,698.3 → 1,736.2 | 0.185% → 0.111% | 1,699.5 → 1,737.4 |

The starred control overlapped compilation and tests. Its times are for
context only. The three uncontended pairs were already below 5% before
compaction. They show no consistent end-to-end speedup. Publication
measures finalization and output inside the planner. Process wall includes
startup and fixture setup, excluding post-run report analysis.

All 56,672 windows matched the full streams in discovery order, IDs,
pairs, bounds, sample counts, margins and canonical evidence hashes.
Schedules, science (activities, requests, balances and scheduling search),
physical evidence and decision outcomes matched. For the reconstructed
decision comparison the control's omitted attachments were replaced by the
corresponding digest links. The adapter reproduced all 575 sampled
non-inline windows (156, 155, 132 and 132 in table order). They included
106 midnight-wrap requests, 160 incoming screen refusals and 69 static
refusals. Samples can belong to more than one category.

The [complete fleet days](#complete-fleet-days-at-6000-spacecraft) use the current directory format.

#### Reproducing publication measurements

To reproduce, use the [standby admission file and production build](#reproducing-the-standby-comparison).
Pass extensionless native library paths. Use a fresh directory and
add `--reduced-demand` at 64. Repeat for `mixed`.

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 16 \
  --design illumination --availability twilight --admission "$ADMISSION" \
  --time-blocks --certified-interiors --demand-seconds 40 \
  --anchor-step-s 30 --coarse-scan-s 30 --rss-limit-mib 8192 \
  --verification-budget 2000000000 --timeout-s 3600 \
  --illumination-nif "$NIF" --prepare-nif "$PREPARE" --platform-nif "$PLATFORM_NIF" \
  --report-stream "$REPORT" --partitioned-report --publication-only

cd packages/orbital_mission_reference
MIX_ENV=prod mix run --no-compile ../orbital_bench/dev/benchmark_verified_fleet.exs \
  --design illumination --assets 6000 --workers 4 --discovery-only \
  --probe-seconds 60 --publication-probe --illumination-nif "$NIF" \
  --prepare-nif "$PREPARE" --path-kernel native --platform-nif "$PLATFORM_NIF"
```

The historical control used revision `ec15d08fe` with the same native
kernels loaded, moving-limb checks enabled, the propagation and discovery
trace arities corrected, and the single gzip writer. Current single-file
writers also compact shared-demand opportunities.

## Parallel audits for bounded verified routes

This section supersedes the [ordered scheduler measurements](#where-the-ordered-scheduler-spends-time)
and the earlier single-successor retry policy. It applies to the bounded
planner. The compact global planner still carries a shared evaluator state
through its ordered route fold.

### What can run independently

Each [twilight site](fleet_day_designs.md#twilight-demand) has one local
window. The 84 extra UTC segments at midnight share their site's 40 seconds.
Independent allowances for those segments would change demand. Spacecraft
also carry tokens, attitude and battery state across the day. Trimming a
route at a time boundary can change both neighboring slews.

The scheduler keeps one balance per site and uses optimistic execution in a
[preset order](https://arxiv.org/abs/2203.06871). A worker plans a whole
spacecraft against a snapshot. The coordinator compares every candidate
site with the ledger after earlier spacecraft in input order. If anything
changed, it reruns selection with current balances. A worker can reuse a
trial proof only for the same immutable job, matching prepared sessions
and exact ordered route. A spare worker may retry any completed stale
proposal once, lowest index first. A stale early retry gets a final fresh
attempt at the head. Errors from obsolete snapshots are discarded except
for admission failures.

After each debit the coordinator signals local proposals whose candidate
site balances have changed. These workers finish the current trial and stop
before the next check. Completed trials stay charged. The retry can reuse
their proofs under the same session and route identity checks. The head
still validates the snapshot, including for an early retry. Remote workers
finish their proposals and use the same ordered validation.

The winning local route determines the debit. An independent sampled check
can reject the run but cannot select a different route. The coordinator
therefore applies the validated debit immediately and queues the check
alongside later proposals. Only the winning opportunities and their sessions
remain resident for replay. Proposals have priority. The same worker and
retained-byte limits cover both stages, and each asset holds its admission
slot through ordered publication. With one worker, each asset finishes
before the next starts.

For nonempty routes using standby bounds and a wait policy, an audit worker
rebuilds the bookings in a fresh replay cache with standby bounds disabled.
The coordinator compares the ordered opportunity IDs, sites, starts and
ends exactly against the debit. A mismatch or failed audit aborts the run.
Audit results are consumed in asset order, so the first failing asset wins
even when its audit finishes later. Published activities, physical hashes
and resource verdicts come from this replay. The local standby certificate
stays with the route. No report is returned until all checks pass. Empty
routes and configurations without a separate audit use the original
single-stage check. Discarded proposals no longer receive independent
winner audits.

All attempts consume replay credits, including discarded proposals, early
retries, audits and work lost to a worker failure. Without worker loss the
limit per asset is three planning attempts and one independent audit.
Timing can affect admission near a limit. Use one worker for reproducible
serial admission. With sufficient credits, the same snapshots at validation
and the same ordered debits give the serial schedule by induction.

### Baseline and dependency measurements

Fresh production VMs ran the [bounded benchmark](#bounded-planner) on an
eight-core Apple M1 Pro with macOS 26.6.2, OTP 29.0.5 and Elixir 1.20.4.
Both designs used 2,000 sites over 24 hours, four workers, prefetch depth
two, 192 MiB retained data, eight repairs and no trial override. The mixed
16-member control took 284.21 s without tracing and 289.13 s with tracing
(+1.7%). All three digests and 59,871,849 callbacks matched. The baseline
below includes the trace at 16 and 64.

Blocked time counts intervals with a completed successor waiting behind the
head. Idle time sums unused worker slots during those intervals. There was
no gap waiting for the next head to arrive. Early retry counts show stale
again / attempted. The final column gives independent replay worker-seconds
on committed / discarded attempts.

| Fleet | Stale assets | Early retries | Blocked s | Idle worker-s | Audit worker-s |
|---|---:|---:|---:|---:|---:|
| Mixed 16 | 14 | 5 / 8 | 238 | 370 | 159 / 367 |
| Illumination 16 | 15 | 13 / 13 | 351 | 511 | 225 / 561 |
| Mixed 64 | 61 | 22 / 43 | 1,358 | 1,673 | 863 / 1,609 |
| Illumination 64 | 63 | 60 / 61 | 1,508 | 1,840 | 968 / 2,387 |

An offline trace compared raw balances with a hypothetical effective read.
For one opportunity, both balances had to cover the same representable
duration at every candidate start. For multiple windows the model summed
one duration per opportunity only on the exact integer grid. The graph
includes all earlier writers to sites where final demand can affect this
asset. Critical paths use first-attempt worker time, since a later retry
can hit a cached proof. Each pair gives raw / effective values.

| Fleet | Invalid attempts | Dependency edges | Critical path s |
|---|---:|---:|---:|
| Mixed 16 | 19 / 13 | 59 / 45 | 321 / 181 |
| Illumination 16 | 28 / 26 | 115 / 113 | 488 / 444 |
| Mixed 64 | 83 / 71 | 795 / 684 | 1,100 / 815 |
| Illumination 64 | 123 / 117 | 1,738 / 1,676 | 1,677 / 1,484 |

A four-worker simulation with proposal priority and eight outstanding assets
estimated 619 s for mixed 64 with separate audits, 615 s with independent
out-of-order debits, 603 s with effective reads, and 594 s with both.
Illumination 64 stayed near 527 s in all four cases. Neither optimization
cleared the 5% threshold. The implementation keeps raw validation and ordered
debits. These estimates use known final writes, observed attempt costs,
cold costs for missing retries and about 20 s per audit allocated from
aggregate measurements. They omit discovery and contention and cannot
predict the writes of an unobserved speculative route.

### Measured results with parallel audits

Every schedule, physical evidence and science digest matched the ordered
control at all six sizes and designs. All planning, path and resource
statuses were supported. Runs used the full site set even at 256, with
a 9,000 s timeout per 256-member run. The 256 controls ran without tracing.
Each control ran once. Wall times and total occupancy show both new runs
at 16 and 64. Other new columns use their arithmetic mean unless marked
as peaks. Times exclude VM startup and input construction.

| Fleet | Bookings | Credited s | Old wall s | New wall s | Old scheduling s | New scheduling s | Scheduling reduction |
|---|---:|---:|---:|---:|---:|---:|---:|
| Mixed 16 | 161 | 3,220 | 289.1 | 214.5 / 215.0 | 286.3 | 212.0 | 25.9% |
| Mixed 64 | 1168 | 23,360 | 1,434.7 | 724.3 / 730.9 | 1,431.9 | 724.9 | 49.4% |
| Mixed 256 | 2723 | 54,460 | 3,716.9 | 2,096.7 | 3,714.1 | 2,093.9 | 43.6% |
| Illumination 16 | 186 | 3,720 | 424.7 | 199.6 / 197.5 | 420.3 | 194.2 | 53.8% |
| Illumination 64 | 664 | 13,280 | 1,601.7 | 591.8 / 573.5 | 1,597.4 | 578.2 | 63.8% |
| Illumination 256 | 2538 | 50,760 | 5,483.7 | 2,002.9 | 5,479.4 | 1,998.5 | 63.5% |

Scheduling seconds per spacecraft at 16, 64 and 256 were 13.25, 11.33
and 8.18 for mixed, and 12.14, 9.03 and 7.81 for illumination.
The per-spacecraft ratios for 16→64, 64→256 and 16→256 were 0.85,
0.72 and 0.62 for mixed and 0.74, 0.86 and 0.64 for illumination.
Both 64→256 ratios stayed below 1.25. Demand saturation helps mixed
scaling. At 256, 55 mixed and three illumination spacecraft had no
winner to audit.

Total occupancy divides summed worker time by scheduling wall time and
four slots. Useful occupancy excludes discarded attempts. Waste and audit
work are worker-seconds. Peak backlog includes queued and running checks.
Delay is the mean time from debit until the coordinator receives the
audit result. Mixed 16 finished sooner despite lower total occupancy.

| Fleet | Old total | New total | Useful | Waste s | Audit s | Audits | Peak backlog | Delay s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Mixed 16 | 67.1% | 65.49% / 66.23% | 49.2% | 141.7 | 326.6 | 16 | 8 | 33.4 |
| Mixed 64 | 69.3% | 85.58% / 85.49% | 64.8% | 602.3 | 1,377.4 | 64 | 8 | 39.5 |
| Mixed 256 | 78.7% | 89.14% | 78.7% | 871.3 | 4,705.7 | 201 | 8 | 39.8 |
| Illumination 16 | 66.1% | 79.19% / 79.30% | 55.3% | 186.0 | 349.3 | 16 | 6 | 30.6 |
| Illumination 64 | 69.2% | 91.61% / 91.58% | 73.1% | 427.2 | 1,408.0 | 64 | 8 | 41.0 |
| Illumination 256 | 71.6% | 96.67% | 84.7% | 953.4 | 5,790.0 | 253 | 8 | 45.9 |

The following pairs give old / new measurements. Discovery includes setup.
Coordinator time includes waits. Ledger time previously included report
assembly and now measures only debits. Both were under 17 ms per run.
Verification and sampled audit are worker-seconds on committed attempts.
These stages overlap. A fresh check for every validated nonempty winner
raises committed audit time because the old code could reuse the audit of
a discarded attempt. The new pipeline spends zero audit time on discarded
attempts. At 256 those discarded audits had cost 4,541 worker-seconds for
mixed and 9,252 for illumination.

| Fleet | Discovery s | Coordinator s | Ledger ms | Verification s | Sampled audit s | Million callbacks |
|---|---:|---:|---:|---:|---:|---:|
| Mixed 16 | 14.73 / 14.81 | 274.22 / 199.79 | 0.80 / 0.11 | 78.18 / 85.76 | 159.47 / 326.54 | 59.87 / 42.05 |
| Mixed 64 | 59.06 / 59.73 | 1,375.41 / 667.62 | 4.54 / 0.78 | 490.43 / 487.02 | 862.71 / 1,377.18 | 299.70 / 171.55 |
| Mixed 256 | 239.41 / 244.23 | 3,477.25 / 1,852.17 | 14.29 / 1.82 | 1,621.08 / 1,862.43 | 3,422.28 / 4,705.09 | 920.48 / 563.57 |
| Illumination 16 | 18.12 / 19.31 | 406.35 / 179.06 | 0.90 / 0.15 | 66.12 / 71.72 | 225.37 / 349.21 | 93.41 / 44.67 |
| Illumination 64 | 69.35 / 72.35 | 1,532.17 / 510.10 | 4.42 / 0.49 | 181.75 / 252.85 | 967.78 / 1,407.78 | 364.83 / 156.96 |
| Illumination 256 | 265.72 / 283.51 | 5,217.70 / 1,719.09 | 16.11 / 1.81 | 655.86 / 905.99 | 3,608.02 / 5,789.23 | 1,410.53 / 573.93 |

The eight-asset window still limits admission. Releasing unused windows and
sessions at debit reduced the retained peak in every case. No run waited
for the retained-byte limit.

| Fleet | Asset limit wait s | Worker slot wait s | Final drain s | Peak retained MiB |
|---|---:|---:|---:|---:|
| Mixed 16 | 33.5 / 62.3 | 87.4 / 2.8 | 153.1 / 134.6 | 14.9 / 12.6 |
| Mixed 64 | 830.1 / 544.8 | 338.7 / 48.5 | 205.9 / 73.7 | 14.9 / 12.6 |
| Mixed 256 | 2,206.6 / 1,666.4 | 1,253.4 / 175.8 | 15.5 / 8.2 | 14.9 / 12.6 |
| Illumination 16 | 67.1 / 78.1 | 129.3 / 11.8 | 209.6 / 88.9 | 26.6 / 20.3 |
| Illumination 64 | 1,138.4 / 389.9 | 134.9 / 27.7 | 257.6 / 91.7 | 28.2 / 25.5 |
| Illumination 256 | 4,769.1 / 1,577.8 | 336.3 / 102.5 | 108.6 / 36.0 | 28.4 / 26.8 |

## Verified demand and route screening

These measurements supersede the [standby comparison](#standby-between-bookings)
for route selection. **C** is the archived standby planner, which assigned
demand before verification. **F** gives later spacecraft the demand left by
earlier verified bookings, with route screens and battery checkpoints off.
**S** uses the same ledger with [route screening](attitude_planning.md#screening-shared-demand-routes)
and checkpoints. S is the default for compact partitioned shared demand with
attitude verification and more than twelve eligible windows.

### Delivered service and acceptance

Feedback increased verified service in every fleet. F and S delivered
identical schedules. The first table retains the old denominators so the
effect of the larger shortlist is visible. Eligible here means the shortlist
after static token refusals. Rates are bookings divided by shortlist and
eligible counts respectively.

| Fleet | Run | Bookings | Credited s | Shortlist | Token refusals | Eligible | All / eligible | Wall s | Peak MiB |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Mixed 16 | C | 436 | 8720 | 1520 | 84 | 1436 | 28.7% / 30.4% | 819.0 | 1694.4 |
| Mixed 16 | F | 480 | 9600 | 2237 | 268 | 1969 | 21.5% / 24.4% | 694.6 | 1775.2 |
| Mixed 16 | S | 480 | 9600 | 2237 | 268 | 1969 | 21.5% / 24.4% | 366.8 | 1264.4 |
| Illumination 16 | C | 501 | 10020 | 2222 | 620 | 1602 | 22.5% / 31.3% | 450.3 | 1835.3 |
| Illumination 16 | F | 706 | 14120 | 4896 | 1727 | 3169 | 14.4% / 22.3% | 428.4 | 2553.0 |
| Illumination 16 | S | 706 | 14120 | 4896 | 1727 | 3169 | 14.4% / 22.3% | 306.1 | 1498.6 |
| Mixed 64 | C | 175 | 3500 | 351 | 0 | 351 | 49.9% / 49.9% | 702.6 | 932.8 |
| Mixed 64 | F | 287 | 5740 | 674 | 0 | 674 | 42.6% / 42.6% | 799.1 | 1238.7 |
| Mixed 64 | S | 287 | 5740 | 674 | 0 | 674 | 42.6% / 42.6% | 766.3 | 933.7 |
| Illumination 64 | C | 131 | 2620 | 350 | 0 | 350 | 37.4% / 37.4% | 660.7 | 911.7 |
| Illumination 64 | F | 295 | 5900 | 1219 | 0 | 1219 | 24.2% / 24.2% | 751.1 | 1541.1 |
| Illumination 64 | S | 295 | 5900 | 1219 | 0 | 1219 | 24.2% / 24.2% | 753.2 | 1093.7 |

A spacecraft can spend at most 48 tokens. Summing the smaller of 48 and
each spacecraft's shortlist gives ceilings of 687, 768, 674 and 1,186
bookings in table order. Even perfect physical success on illumination 16
could therefore deliver at most 15.7% of the expanded shortlist. The
earlier 34.6% ceiling used the shorter C list.

In S the incoming screen stops infeasible acquisitions and witnessed
limb violations before tracking. Physical proposals include every battery
refusal. The last column adds acquisition refusals back to the denominator
because C already detected them before tracking. All four rates still
exceed 50% under this convention.

| Fleet | Limb | Acquisition | Physical | Accepted | Physical median / p90 ms | Including acquisition |
|---|---:|---:|---:|---:|---:|---:|
| Mixed 16 | 1130 | 183 | 656 | 73.2% | 25.18 / 937.17 | 480 / 839 = 57.2% |
| Illumination 16 | 2089 | 166 | 914 | 77.2% | 25.19 / 41.05 | 706 / 1080 = 65.4% |
| Mixed 64 | 338 | 16 | 320 | 89.7% | 20.50 / 296.88 | 287 / 336 = 85.4% |
| Illumination 64 | 837 | 31 | 351 | 84.0% | 19.05 / 247.04 | 295 / 382 = 77.2% |

### Rejections and paired audit

Incoming totals include kinematics and path failures. Each triple is
initial / parked / chained. A failed acquisition may have no plan, so its
source is recorded only as initial or previous booking. The final two
columns divide C by the residual count, first after both incoming checks,
then counting acquisition refusals as physical.

| Fleet | C incoming | F incoming | Limb stopped | Limb remaining | Other incoming remaining | Reduction | Including acquisition |
|---|---:|---:|---|---|---|---:|---:|
| Mixed 16 | 926 | 1398 | 262 / 816 / 52 | 2 / 0 / 43 | Sun 5 / 34 / 1 | 926 / 85 = 10.9× | 926 / 268 = 3.5× |
| Illumination 16 | 1038 | 2300 | 75 / 1959 / 55 | 0 / 3 / 46 | Beam 0 / 1 / 0 | 1038 / 50 = 20.8× | 1038 / 216 = 4.8× |
| Mixed 64 | 167 | 369 | 117 / 216 / 5 | 0 / 0 / 5 | Sun 1 / 9 / 0 | 167 / 15 = 11.1× | 167 / 31 = 5.4× |
| Illumination 64 | 207 | 873 | 290 / 530 / 17 | 2 / 1 / 3 | None | 207 / 6 = 34.5× | 207 / 37 = 5.6× |

Counting acquisition as physical, as C did, the fivefold reduction in
incoming failures was met at 64 members (5.4× and 5.6×) and missed at 16
(3.5× and 4.8×). S moves the same acquisition check earlier. Excluding
those refusals gives reductions of 10.9× to 34.5×. Against F on identical
shortlists, counting acquisition as physical gives reductions of 5.2×,
10.6×, 11.9× and 23.6× in table order.

Insufficient time accounted for 182, 147, 16 and 27 refusals and endpoint
rates for 1, 19, 0 and 4. Of these combined totals 4, 2, 0 and 18 were initial. The remaining
limb failures require checks beyond the moving-section probe. Other
physical failures were activity path (12, 28, 6, 18), terminal path
(46, 110, 12, 25), outgoing timing (0, 19, 0, 7), tracking (0, 1, 0, 0)
and battery (33, 0, 0, 0).

**The battery target was missed.** Mixed 16 had 27 resource failures in C
and 33 in both F and S, against a target of at most five. The optimistic
bound caught all 33 before full fallback, after path verification. Of
these, 21 followed park and 12 were chained. The ledger offers more
windows and the bound saves replay work without altering feasibility.
Only a verified booking spends demand. Combined incoming and resource
failures fell from 953 to 118 (8.1×), or to 301 (3.2×) if acquisition
counts as physical. The other three fleets had no resource failures.

The audit joined F and S by opportunity ID on the same committed prefix.
All 56,672 decision rows matched in order, selection, attempted starts and
statuses. Schedule and per-asset verdict hashes matched in every pair.
Every asset passed independent horizon and resource checks. Of 1,346,
2,255, 354 and 868 witnessed refusals (including battery), the control
rejected every one. Scope and rule agreed except on five illumination-16
starts and one illumination-64 start. The earlier limb probe preempted
four outgoing timing failures and one tracking acceleration failure at 16,
and one outgoing timing failure at 64. This changes the attempt-reason
digest on both illumination runs.

### Where the time went

All stages are seconds except the last two columns, which cover the whole
shortlist in milliseconds. Selection includes the per-asset ledger fold.
Rebuild is the interval before final horizon verification less timed
decisions, so it also includes coordination and interleaved selection.
Stages overlap. Timings are single runs on the same M1 Pro as C, one
fleet VM at a time. Some controls overlapped compilation and tests.
Small differences are sensitive to host load.

| Fleet | Run | Discovery | Selection | Decisions | Rebuild | Horizon | Resources | Publish | Median ms | p90 ms |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Mixed 16 | C | 13.32 | 0.17 | 624.15 | 96.62 | 19.1 | 62.83 | 1.47 | 7.22 | 288.66 |
| Mixed 16 | F | 13.36 | 0.13 | 485.23 | 100.09 | 24.36 | 67.73 | 2.59 | 6.05 | 31.72 |
| Mixed 16 | S | 13.4 | 0.13 | 169.41 | 94.68 | 22.71 | 64.08 | 1.38 | 0.39 | 30.58 |
| Illumination 16 | C | 18.77 | 0.27 | 253.69 | 90.6 | 21.2 | 62.43 | 2.05 | 6.36 | 28.54 |
| Illumination 16 | F | 21.43 | 0.49 | 199.34 | 86.74 | 43.3 | 71.52 | 4.11 | 6.52 | 33.61 |
| Illumination 16 | S | 19.12 | 0.27 | 97.09 | 77.4 | 41.38 | 67.77 | 2.11 | 0.34 | 24.51 |
| Mixed 64 | C | 51.3 | 0.21 | 16.68 | 227.49 | 243.09 | 159.5 | 2.91 | 16.39 | 269.83 |
| Mixed 64 | F | 64.11 | 0.36 | 25.4 | 308.86 | 179.04 | 215.22 | 3.06 | 12.94 | 43.49 |
| Mixed 64 | S | 49.73 | 0.28 | 23.26 | 303.35 | 178.19 | 207.29 | 3.06 | 9.52 | 39.48 |
| Illumination 64 | C | 69.13 | 0.44 | 10.13 | 100.0 | 389.67 | 84.64 | 5.19 | 9.67 | 29.44 |
| Illumination 64 | F | 69.13 | 0.73 | 26.03 | 231.2 | 253.84 | 163.98 | 5.49 | 7.79 | 30.46 |
| Illumination 64 | S | 69.48 | 0.83 | 20.03 | 237.4 | 258.52 | 160.83 | 5.5 | 0.51 | 31.2 |

At 64 members S took 9% and 14% longer than C. Mixed rebuilt 112 extra
bookings and illumination 164. Rebuild and final resource times rose on
both. Wall seconds per verified booking fell from 4.01 to 2.67 and from
5.04 to 2.55 respectively. On identical service, S saved 2.14 and 6.00
seconds in decisions versus F, with effectively flat total wall time on
illumination 64. At 16 members the larger gains include battery reuse.

The arc column averages acquisition and probe time over all eligible
arcs. Probe and energy cells give calls / mean milliseconds per call.
A pass includes deferral. The last column divides the F minus S decision
time by early incoming refusals. It includes all changes in verification
cost, especially battery savings at 16. It cannot isolate the causal
saving of one limb check.

| Fleet | Run | Arcs | Arc ms | Limb pass | Limb refuse | Energy pass | Energy refuse | Net ms per early refusal |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Mixed 16 | S | 1969 | 0.245 | 438 / 0.362 | 1130 / 0.193 | 81 / 12.445 | 33 / 6.388 | 240.534 |
| Illumination 16 | S | 3169 | 0.237 | 601 / 0.331 | 2089 / 0.177 | 24 / 12.804 | — | 45.344 |
| Mixed 64 | S | 674 | 0.348 | 300 / 0.391 | 338 / 0.241 | — | — | 6.062 |
| Illumination 64 | S | 1219 | 0.249 | 330 / 0.304 | 837 / 0.158 | — | — | 6.921 |

Arc screening took 0.483, 0.752, 0.235 and 0.304 seconds in total.
The optimistic energy test took 1.008 seconds on mixed passes and 0.211
on refusals, and 0.307 seconds on illumination passes. Neither 64-member
case needed it. Mixed 16 needed full sampled fallback on 81 of 114
inconclusive bounds and illumination 16 on all 24. The two reused 231
and 63 cadence checkpoints, skipping 10,146,782 and 1,684,091 intervals.

On mixed 16, disabling only checkpoints preserved every decision,
attempt reason, schedule and final verdict. Wall time rose from 366.8 to
538.8 seconds and decisions from 169.4 to 341.5 seconds. The sampled
resource timer (including final checks) was 519.3 seconds in F, 378.6
with screens alone and 207.7 with checkpoints. Thus the observed drop
before checkpoint reuse was 140.7 seconds across 33 avoided full
rejections, about 4.26 seconds each, and reuse saved a further 170.9
seconds on that timer. These are paired differences subject to run noise.

### Bounded route trials

Each asset had eight repairs and up to 32 extra screen refusals.
Every run spent all 128 repairs. Early refusals let search try other
extensions. Each winning route passed independent replay. Both controls
reproduced C schedules and physical evidence hashes.

| Fleet | Control bookings / s credited | Screened bookings / s credited | Wall s control / screened | Incoming / outgoing limb | Assets reaching cap | Audit wall s |
|---|---:|---:|---:|---:|---:|---:|
| Mixed 16 | 83 / 1660 | 161 / 3220 | 121.34 / 276.31 | 317 / 24 | 8 | 292.50 |
| Illumination 16 | 88 / 1760 | 186 / 3720 | 310.91 / 424.61 | 461 / 21 | 12 | 447.89 |

The additional service costs time, particularly on mixed, where seconds
per booking rose from 1.46 to 1.72. On committed attempts the extension
probes took 0.210 and 0.256 worker seconds respectively. The battery
screen took 0.990 and 0.505 seconds across 81 and 40 calls with no
refusals. A battery refusal would still cost a full path check without
using a repair. Speculative attempts add work outside these counters.

The audit separately replayed each refused draft before continuing the
same search. It preserved both screened schedules, physical evidence
hashes and witness sequences. All 341 mixed and 482 illumination drafts
failed replay. Scope and rule matched the first reported failure on 253
and 310 drafts, and a later reported failure on 88 and 169. Three outgoing
illumination witnesses instead had activity and incoming limb failures
in the audit. No refusal removed a feasible draft.

### Reproducing the route comparison

Use the [standby admission file and production build](#reproducing-the-standby-comparison).
Use a fresh report path per run. Change the design and size, adding
`--reduced-demand` at 64. Add `--no-route-screens` for F or
`--no-battery-checkpoints` for the checkpoint comparison.

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 16 \
  --design mixed --availability twilight --admission "$ADMISSION" \
  --time-blocks --certified-interiors --demand-seconds 40 \
  --anchor-step-s 30 --coarse-scan-s 30 --rss-limit-mib 8192 \
  --verification-budget 2000000000 --timeout-s 9600 \
  --illumination-nif "$NIF" --report-stream "$REPORT" --publication-only
```

For bounded planning repeat the [16-member command](#bounded-planner)
with each design. Use `--no-route-screens` for the control and
`--audit-screens` for the separate refusal replay.

## Standby between bookings

For the historical C results and the commands in this section, use
revision `c01962edc`. Current runs use [verified demand](#verified-demand-and-route-screening).

The [fixed standby policy](fleet_day_designs.md#battery-aware-waits-and-terminal-attitude)
increased verified service on both primary workloads. The median physical
decision took **7.48 ms on illumination-16** and **16.39 ms on mixed-64**.
Both met the 100 ms median target. **Neither met the greater-than-50%
acceptance target.** The figures below supersede earlier per-proposal
measurements in this guide, which used different initial attitudes, wait
policies or verification methods.

A uses the prior power-aware policy and idle battery certificate. C starts
at the terminal pose, parks when a 60 s dwell fits and uses
[standby and phase energy bounds](attitude_planning.md#standby-between-bookings).
Both retain the global selector, 48 observation tokens per member and the
original independent final checks. The 16-member cases use full twilight
demand and the 64-member cases activate 250 of 2,000 sites. Each booking
delivers 20 s against 40 s requested per active site.

| Fleet | Run | Verified bookings | Credited s | Physical / all proposals | Accepted physical / all | Wall s | Peak MiB |
|---|---|---:|---:|---:|---:|---:|---:|
| Illumination 16 | A | 375 | 7500 | 2050 / 2222 | 18.29% / 16.88% | 3895.2 | 2414.1 |
| Illumination 16 | C | 501 | 10020 | 1602 / 2222 | 31.27% / 22.55% | 450.3 | 1835.3 |
| Mixed 64 | A | 161 | 3220 | 351 / 351 | 45.87% / 45.87% | 2494.2 | 1070.0 |
| Mixed 64 | C | 175 | 3500 | 351 / 351 | 49.86% / 49.86% | 702.6 | 932.8 |
| Mixed 16 | A | 256 | 5120 | 1520 / 1520 | 16.84% / 16.84% | 3813.1 | 1743.0 |
| Mixed 16 | C | 436 | 8720 | 1436 / 1520 | 30.36% / 28.68% | 819.0 | 1694.4 |
| Illumination 64 | A | 87 | 1740 | 350 / 350 | 24.86% / 24.86% | 1705.7 | 928.0 |
| Illumination 64 | C | 131 | 2620 | 350 / 350 | 37.43% / 37.43% | 660.7 | 911.7 |

The physical denominator excludes only static token refusals. All path,
kinematic, endpoint and resource failures count. The original all-proposals
rate is shown alongside it. On illumination-16 even perfect verification
could use at most 768 tokens for 2,222 proposals (34.56%). The actual
allocation across assets tightens this to 744 (33.48%). On mixed-64 no
member received more than 29 proposals, so all 351 fit (100% ceiling).

### Decision times and refusals

Times in milliseconds measure monotonic intervals between coordinator
decisions. The first starts at candidate evaluation and includes setup.
It is shown separately and included in the distributions. The median
averages the middle pair for even populations. The p90 uses nearest rank.

| Fleet | Run | First | Median physical / all | p90 physical / all |
|---|---|---:|---:|---:|
| Illumination 16 | A | 11835.23 | 82.19 / 75.57 | 8279.92 / 8050.97 |
| Illumination 16 | C | 615.51 | 7.48 / 6.36 | 32.47 / 28.54 |
| Mixed 64 | A | 98.61 | 5048.73 / 5048.73 | 11590.52 / 11590.52 |
| Mixed 64 | C | 126.06 | 16.39 / 16.39 | 269.83 / 269.83 |
| Mixed 16 | A | 193.34 | 223.37 / 223.37 | 8002.53 / 8002.53 |
| Mixed 16 | C | 230.26 | 7.75 / 7.22 | 3870.76 / 288.66 |
| Illumination 64 | A | 11040.47 | 994.13 / 994.13 | 10273.83 / 10273.83 |
| Illumination 64 | C | 423.69 | 9.67 / 9.67 | 29.44 / 29.44 |

Each refusal is classified by the first attempted start. The percentages
use the physical denominator. Kinematics includes incoming and outgoing
transitions and tracking acceleration.

| Fleet | Run | Incoming path | Activity path | Terminal path | Battery | Kinematics | Tokens |
|---|---|---:|---:|---:|---:|---:|---:|
| Illumination 16 | A | 1445 (70.5%) | 10 | 132 | 11 (0.5%) | 77 | 172 |
| Illumination 16 | C | 953 (59.5%) | 13 | 38 | 0 (0.0%) | 97 | 620 |
| Mixed 64 | A | 164 (46.7%) | 1 | 16 | 1 (0.3%) | 8 | 0 |
| Mixed 64 | C | 159 (45.3%) | 1 | 8 | 0 (0.0%) | 8 | 0 |
| Mixed 16 | A | 1079 (71.0%) | 4 | 64 | 34 (2.2%) | 83 | 0 |
| Mixed 16 | C | 770 (53.6%) | 9 | 38 | 27 (1.9%) | 156 | 84 |
| Illumination 64 | A | 226 (64.6%) | 3 | 27 | 0 (0.0%) | 7 | 0 |
| Illumination 64 | C | 200 (57.1%) | 3 | 9 | 0 (0.0%) | 7 | 0 |

In C, 952 of 953 failed illumination-16 incoming paths violated the limb
rule and one failed the reflected-beam check. On mixed-64 the incoming
failures comprised 154 limb and five Sun failures. One more booking would
have cleared 50% on mixed-64.

The incoming limb failures mostly occurred when leaving the fixed park
pose. The table splits the first attempted start by the source of the
acquisition. Initial departures have no previous booking. After a return
to park, every reported limb failure was in maneuver mode after braking
and the entry switch, placing it on the departure leg. Chained paths go
directly from a prior booking, with a possible wait at the stopped source
attitude. They include failures during that wait.

| C fleet | From initial park | After return to park | Chained | Total |
|---|---:|---:|---:|---:|
| Illumination 16 | 25 | 876 | 51 | 952 |
| Mixed 64 | 72 | 78 | 4 | 154 |
| Mixed 16 | 249 | 428 | 55 | 732 |
| Illumination 64 | 56 | 138 | 6 | 200 |

A stationary standby certificate cannot clear a departing slew. For
route selection, testing only direct links between activities would miss
901 of 952 incoming limb failures on illumination-16 and 150 of 154 on
mixed-64.

### Stage times and controls

All stage times are seconds. Decisions sum the individual intervals.
Rebuild covers the time from the last decision to the horizon pass,
including reconstructing and checking final transitions. The remaining
wall time includes process startup, preparation and reporting overhead.

| Fleet | Run | Discovery | Selection | Decisions | Rebuild | Horizon | Resources | Publication |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Illumination 16 | A | 18.79 | 0.26 | 3696.42 | 103.37 | 9.4 | 63.55 | 2.18 |
| Illumination 16 | C | 18.77 | 0.27 | 253.69 | 90.6 | 21.2 | 62.43 | 2.05 |
| Mixed 64 | A | 50.34 | 0.22 | 1779.66 | 237.81 | 254.91 | 166.83 | 3.04 |
| Mixed 64 | C | 51.3 | 0.21 | 16.68 | 227.49 | 243.09 | 159.5 | 2.91 |
| Mixed 16 | A | 13.13 | 0.16 | 3617.46 | 100.52 | 17.18 | 61.95 | 1.41 |
| Mixed 16 | C | 13.32 | 0.17 | 624.15 | 96.62 | 19.1 | 62.83 | 1.47 |
| Illumination 64 | A | 68.57 | 0.43 | 1061.79 | 97.87 | 385.36 | 85.05 | 5.17 |
| Illumination 64 | C | 69.13 | 0.44 | 10.13 | 100.0 | 389.67 | 84.64 | 5.19 |

The corresponding B controls used C’s policy with `--no-standby-bounds`.
They retained the idle-only battery shortcut. The 2,222 illumination-16
and 351 mixed-64 proposals matched C exactly in count, schedule, decision
outcomes including attempted starts, and per-asset horizon and resource
verdicts. These comparisons hash the published values independently of
sample versus certificate evidence. The published transition, horizon and
per-asset resource frames were byte-identical. The overall attitude digest
changes because evaluation counts differ and C adds standby certificates.
B took 4,884.6 and 2,589.9 s,
respectively. All primary runs passed the final checks without a reserve
violation or audit disagreement.

| C fleet | Certified waits | Battery proofs | Full fallbacks | Prepare s | Analytical energy s | Local replay s |
|---|---:|---:|---:|---:|---:|---:|
| Illumination 16 | 1703 | 446 | 55 | 0.615 | 0.186 | 4.353 |
| Mixed 64 | 491 | 175 | 0 | 1.175 | 0.019 | 0.149 |
| Mixed 16 | 1443 | 317 | 146 | 0.511 | 0.172 | 4.052 |
| Illumination 64 | 430 | 131 | 0 | 0.927 | 0.030 | 0.253 |

On the two-member illumination subset, sampling short phases when the
first bound was inconclusive reduced full fallbacks from 95 to one and
wall time from 402.5 to 37.9 s. On the mixed pair they fell from 105 to
53 and wall time from 422.8 to 229.0 s. Both comparisons preserved
all 96 bookings, decisions and verdicts. A separate idle-day comparison
used one member from each of the four illumination and six mixed shells.
All ten enclosures were conclusive, with minimum limb clearances from
0.834° to 3.733°. All ten independent horizon replays passed.

### Bounded planner

These historical runs reused an independent audit across retries of the
same winner. The [current scheduler](#parallel-audits-for-bounded-verified-routes)
checks only the winner of the validated proposal.

Each row gives single, isolated process wall times including VM startup.
The control disables standby bounds and keeps the same operating policy.

| Fleet | Bookings | Credited s | Repair failures | Control s | Accelerated s | Audits reused on committed attempts |
|---|---:|---:|---:|---:|---:|---:|
| Illumination 2 | 5 | 100 | 16 | 40.19 | 24.28 | 1 |
| Illumination 16 | 88 | 1,760 | 128 | 691.14 | 296.13 | 5 |
| Mixed 16 | 83 | 1,660 | 128 | — | 119.13 | 8 |

Both illumination pairs matched in accepted and rejected trial counts,
ordered repair decisions, schedule and physical evidence digests, and
every asset field except the standby certificate. All final path and
resource checks passed. At 16 members, acceleration reduced illumination
wall time by 57%. On the two-member case, repeating the audit on stale
retries and disabling exact sampled reuse had cost 49.31 s end to end.
The retry itself fell from 20.72 to 0.41 s with reuse. The earlier
16-member runs without these audit optimizations took 419.63 s for
illumination and 248.30 s for mixed, with identical schedules and physical
evidence to the corresponding accelerated rows.

The [earlier verified fleet comparison](#verified-fleet-day-comparisons)
measured 64 illumination bookings (1,280 s) at 16 members and a median
734.97 s end to end with both optimizations. The older full-demand mixed
experiment verified one booking (20 s). Those historical results use a
different host and policy. Only the illumination rows above have matched
controls for this policy.

From `packages/orbital_mission_reference`, repeat with each design.
Use `--assets 2` for the smaller pair and add `--no-standby-bounds`
for each control.

```sh
/usr/bin/time -lp env MIX_ENV=prod mix run --no-compile ../orbital_bench/dev/benchmark_verified_fleet.exs \
  --illumination-nif "$NIF" --design illumination --assets 16 --sites 2000 \
  --workers 4 --max-repairs 8 --prefetch-batches 2 --retained-mib 192
```

### Reproducing the standby comparison

Single production runs used an eight-core Apple M1 Pro, macOS 26.6.2,
Elixir 1.20.4 and OTP 29. Only one fleet run was active at a time. The
first baseline overlapped compilation and tests. The one-minute load average at C startup ranged from 1.94 to 3.17. Single-run timings
include host variability. A used revision `e2dc7fb16` with an external
monotonic trace of the same two evaluator calls. C and B used the
instrumented driver. Run from the repository root after the production
build, with the native illumination library and admission file specified
by absolute paths. Substitute the design and size, adding
`--reduced-demand` at 64 and using a fresh output file per run.

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 16 \
  --design illumination --availability twilight --admission "$ADMISSION" \
  --time-blocks --certified-interiors --demand-seconds 40 \
  --anchor-step-s 30 --coarse-scan-s 30 --rss-limit-mib 8192 \
  --verification-budget 2000000000 --timeout-s 24000 \
  --illumination-nif "$NIF" --report-stream "$REPORT" --publication-only
```

The admission file for these runs was

```json
{
  "workers": 4,
  "mission_work": 18000000000,
  "spacecraft_work": 3000000,
  "batch_work": 3000000,
  "result_bytes": 33554432,
  "retained_bytes": 1073741824,
  "spool_bytes": 536870912,
  "opportunity_spool_bytes": 51539607552,
  "replay_evaluations": 2000000000,
  "output_bytes": 4294967296
}
```

## Matched power-aware fleet-day trials

Each global trial used 2,000 twilight sites and a 24-hour horizon. The 16-member cases used full demand and the 64-member cases used the same 250 active sites as their controls. Each configuration ran once. The baseline used active transition holds and an orbit-normal terminal pose. The revised study kept the initial pose and used the declared standby windows and parking maneuvers. Final horizon and resource replay supported every credited booking. The four revised runs had no final violations.

| Fleet | Policy | Bookings | Service (s) | Final resource violations | Wall (s) | Peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed 16 | before | 28 | 560.0 | 0 | 3753.3 | 1733.5 |
| Mixed 16 | after | 256 | 5120.0 | 0 | 3776.2 | 1975.8 |
| Illumination 16 | before | 56 | 1120.0 | 0 | 1962.4 | 2368.7 |
| Illumination 16 | after | 375 | 7500.0 | 0 | 3947.1 | 2336.8 |
| Mixed 64 | before | 15 | 300.0 | 3 | 3171.3 | 1159.3 |
| Mixed 64 | after | 161 | 3220.0 | 0 | 2618.9 | 968.6 |
| Illumination 64 | before | 23 | 460.0 | 0 | 1671.2 | 1024.0 |
| Illumination 64 | after | 87 | 1740.0 | 0 | 1883.4 | 862.8 |

The proposal set stayed fixed within each comparison. More illumination proposals passed the incoming path check and reached full resource replay, increasing elapsed time on both illumination workloads. Mixed-64 resource rejections fell from 143 to one, and the run finished sooner. The table gives first-attempt rejection counts. Kinematics includes incoming, outgoing and tracking failures. Tokens are the static activity resource budget.

| Fleet | Policy | Proposed | Incoming path | Activity path | Terminal path | Resource replay | Tokens | Kinematics |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed 16 | before | 1520 | 1227 | 1 | 97 | 147 | 0 | 20 |
| Mixed 16 | after | 1520 | 1079 | 4 | 64 | 34 | 0 | 83 |
| Illumination 16 | before | 2222 | 2050 | 0 | 9 | 70 | 0 | 37 |
| Illumination 16 | after | 2222 | 1445 | 10 | 132 | 11 | 172 | 77 |
| Mixed 64 | before | 351 | 185 | 1 | 6 | 143 | 0 | 1 |
| Mixed 64 | after | 351 | 164 | 1 | 16 | 1 | 0 | 8 |
| Illumination 64 | before | 350 | 302 | 0 | 4 | 16 | 0 | 5 |
| Illumination 64 | after | 350 | 226 | 3 | 27 | 0 | 0 | 7 |

The increase in incoming kinematic rejections came entirely from gaps after a previous booking that were too short for the direct maneuver. Those first-attempt counts rose from 13 to 76 for mixed-16, 13 to 53 for illumination-16, 1 to 8 for mixed-64 and 0 to 2 for illumination-64. Counts for initial gaps and endpoint-rate limits stayed constant in each pair. The planner solves the direct transition before considering parking and keeps the direct route when parking does not fit. Across all four revised trials, zero attempts reported `insufficient_terminal_mode_entry_time`. That reason would count as an outgoing transition in the Kinematics column.

The terminal path check covers the brake, mode switch, slew and final hold. The reported violations occurred on the route from the activity attitude to the terminal pose. Every revised fleet passed its final hold. The planner evaluated the specified eigenaxis slew without searching for an alternate route around the Earth limb. The largest increase was in illumination-16, where 110 requests encountered the limb rule on the terminal route. Each cell below counts requests with at least one terminal issue for that rule. A request can encounter both rules or fail on multiple proposals.

| Fleet | Limb rule, before → after | Sun rule, before → after |
| --- | ---: | ---: |
| Mixed 16 | 89 → 46 | 14 → 19 |
| Illumination 16 | 7 → 110 | 2 → 11 |
| Mixed 64 | 2 → 11 | 4 → 5 |
| Illumination 64 | 2 → 24 | 2 → 4 |

| Fleet | Policy | Discovery (s) | Candidate verification (s) | Final horizon (s) | Final resources (s) | Publication (s) | Candidate replay callbacks | Resource assessments | Mean assessment (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed 16 | before | 13.5 | 3550.7 | 122.7 | 64.0 | 1.2 | 303108216 | 175 | 4.18 |
| Mixed 16 | after | 13.6 | 3676.6 | 17.4 | 65.8 | 1.4 | 345095913 | 290 | 4.07 |
| Illumination 16 | before | 19.8 | 1757.3 | 118.1 | 64.0 | 1.7 | 154565576 | 126 | 3.98 |
| Illumination 16 | after | 19.8 | 3848.3 | 9.8 | 65.3 | 2.2 | 339099379 | 386 | 4.07 |
| Mixed 64 | before | 50.5 | 2400.9 | 472.1 | 242.9 | 3.4 | 224955235 | 158 | 3.92 |
| Mixed 64 | after | 52.1 | 2049.3 | 254.7 | 258.0 | 3.0 | 193890077 | 162 | 4.08 |
| Illumination 64 | before | 72.1 | 900.6 | 451.2 | 240.4 | 5.1 | 85287194 | 39 | 4.01 |
| Illumination 64 | after | 73.0 | 1157.3 | 387.4 | 258.4 | 5.3 | 113600946 | 87 | 3.96 |

Final incoming transitions are counted once per booking. Every spacecraft also had one terminal transition. In the baseline every incoming wait retained the active mode. The final resource timer for each revised spacecraft includes its resource assessment and evidence preparation.

| Fleet | Parked | Standby in place | Active in place | Terminal | Unbooked assets | Idle replay total (s) | Mean per idle asset (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed 16 | 96 | 92 | 68 | 16 | 1 | 4.51 | 4.51 |
| Illumination 16 | 101 | 167 | 107 | 16 | 0 | 0.0 | — |
| Mixed 64 | 125 | 29 | 7 | 64 | 24 | 99.94 | 4.16 |
| Illumination 64 | 54 | 28 | 5 | 64 | 46 | 188.5 | 4.1 |

Parking fit both maneuvers and the required dwell in every parked case. Insufficient park dwell accounted for all other incoming placements (160 mixed-16, 274 illumination-16, 36 mixed-64 and 33 illumination-64).

In the transition microbenchmark, direct construction took 14.26 µs and parked construction took 55.76 µs. Evaluating the same parked path took 1.231 ms with implicit modes and 1.297 ms with explicit phase modes. The candidate callback counter aggregates path and resource work. The resource assessment counts and timers above measure the resource portion separately.

The three mixed-64 spacecraft that previously exhausted their batteries had small solar beta angles at the epoch. The new pose tilted the panel toward the Sun while preserving room for the limb rule. Minimum margins are the lowest values across all three resource cadences.

| Spacecraft | Epoch beta (deg) | Tilt (deg) | Epoch incidence cosine, before / after | Bookings | Revised reserve margin (Wh) |
| --- | ---: | ---: | ---: | ---: | ---: |
| demo-20 | +1.870 | 21.129 | 0.0326 / 0.4078 | 5 | +11.10 |
| demo-51 | −0.234 | 20.945 | 0.0041 / 0.3812 | 0 | +26.40 |
| demo-58 | +1.541 | 21.212 | 0.0269 / 0.4089 | 0 | +22.51 |

A separate zero-booking replay disabled the idle battery certificate and sampled the full day at 10, 2 and 0.5 seconds. All four spacecraft passed horizon and resource checks at every cadence. The lowest stored energy observed was 34.47 Wh for mixed demo-20, 34.40 Wh for demo-51, 30.51 Wh for demo-58 and 28.65 Wh for illumination demo-1. Each previously failing mixed spacecraft had reached 0 Wh with the baseline pose, 8 Wh below reserve.

The following SHA-256 digests identify the published report stream, the schedule and the physical evidence frames. Both versions ran from the same checkout path because the environment evidence records its source file path.

<details><summary>Fleet-day evidence digests</summary>

| Fleet | Policy | Report stream | Schedule | Physical frames |
| --- | ---: | ---: | ---: | ---: |
| Mixed 16 | before | `75071af91bda16e54fcd39b4b6c97f05421b8b9993ffff43d93a0263d0dc809d` | `a37818e18d3e8a636523a971bc724344fcad14efca97e4b9f5da3a85b74f3ec3` | `11ad9c88dce8042d3a5ffc216421348a8199d7bdf20ccc4a2f0773a932864949` |
| Mixed 16 | after | `69a5551887c2b773375987a11528fc55988b6133f0c80a5b142aad026ad238ec` | `4272847ac103a3e4c60f0ad8c2db5e2302d41ac30c9e1196b647de7ca28d5bc2` | `6706b8aecaa8c6c29bcb98f7004c65ac4766c818bc8be72af39563d042a533cc` |
| Illumination 16 | before | `1e8c18e95ef64008d063f9a0c09f0272a07ebeacdf8b57675ea63466e3c34e2d` | `7e7cf6e70365c5bb5b5da695c3ca717d2ae5bca7247092c9dd0dafb03f31fd7e` | `9cf2a4626c9d3636f024f7eb0c0ba79f11645c9b68d550e4edd435c96aed951d` |
| Illumination 16 | after | `02f86c3de81e8e780877572ce36623e40713fc3750cbf2d61c5a3d27e1d01fb6` | `938980f0c8381e455851d9c22a0ead8c41fb974523e075bbaae52e210ba88b8f` | `be63ae4d1d28f32db5e76b1d19811a06a9a817024c9788c2d5fb6ec28be6dd54` |
| Mixed 64 | before | `354fe1f718d472547924426283ad80935929a29f435722a469c47c69b58e87f2` | `32f4a2606dde56beec6b7cf1fb2f5d71b081f7c4c3224d365746c900d987bb52` | `a1b867b915cd1ead598c5d139335d18fbf4baa0b6fc464c157fee0dddac8b8a4` |
| Mixed 64 | after | `ba3fa21fa8d5fc8c952f6e34eb0de8fe7a942ae9c021910b5a7973c3883369e4` | `d73cbb2119bea6a5fbf0ae6f7ef2f0d15a2233f33ff35ca9e1548dcb066a5e2d` | `47997f1db09a238c298a56202a87457052e9b92fd6abba80979b8961be778fe1` |
| Illumination 64 | before | `80629494459f05fa6944098308e9f2dddde7ab53e1c4d674077d2b84549d2261` | `0ef0d7638c6947ad593ef016d85078881dc0b24d137c6a454db4491a446088bf` | `ebe8a952ca66b67aaf101060611d7377a7a3fa2acef5f20a634d13874c8ffba1` |
| Illumination 64 | after | `26ed39b9821b6053782c7fda5369636e21b5f34414cd117650c70e3d273ac210` | `218fcc7cc217adc77bac948573c6f64f1f56e14154981a9803ba65e8b87a1e9d` | `6281b03d2154d3d42836d280a9f00344622631616934c207e04a52c97aaade78` |

</details>

## Calibrated fleet-day measurements

Expanding and calibrating the full 6,000 members took 0.274 s for the four-shell illumination design and 0.258 s for the six-shell mixed design in one production run each. The [design guide](fleet_day_designs.md) gives the numerical checks and shell radius bands.

In the all-day density control, the 16-member mixed fleet began candidate scheduling 61.235 s after preparation started. It reached the 600 s wall deadline in scheduling, with peak child RSS of 1,447.5 MiB. The deadline preceded publication, so bookings, credited seconds and final digests are unavailable for this control.

With one-hour local twilight windows, the same 16-member mixed fleet found 4,173 eligible windows. Replaying its saved routing indices through the production shared-demand selector yielded 1,520 proposals in 46 ms. The end-to-end pilot entered candidate scheduling at 14.117 s. The pilot exhausted its 100,000,000 replay-callback allowance on the next callback, after 1,110.117 s of candidate scheduling and 1,133.03 s wall time. That rate was approximately 90,100 callbacks/s. The pilot spent 65,789 callbacks per queued proposal. Its trace did not count completed evaluations. Peak child RSS was 1,178 MiB. Final resource replay and publication had yet to start, so the verified booking count is unknown.

The two full-demand 16-spacecraft retries use a two-hour deadline, an 8 GiB RSS ceiling, a mission allowance of two billion replay callbacks, and two billion evaluations each for attitude, path and resources. Physical rules and sampling are identical to the pilot.

For each insertion, the global evaluator checks the incoming transition and activity, then the outgoing transition or terminal hold. A proposal that passes these checks reaches the resource evaluator, which constructs the spacecraft timeline from its initial pose to its terminal boundary with the insertion included. Caching and interval proofs can reduce the number of callbacks needed to evaluate that timeline. The timed driver records proposal counts, first-attempt failure reasons, resource assessments and cumulative replay callbacks every ten seconds during physical verification. A selection at this stage is provisional until final horizon and resource replay finish.

The day workload gives each spacecraft 48 observation tokens. Compact replay admits up to 350,000 path samples per segment and 200,000 resource intervals per asset for the full horizon at the original cadence. The report driver streams the complete opportunity, decision and activity tables. It credits a booking only when both the final horizon and resource verdicts for that spacecraft are supported, up to 40 seconds per site across all its request segments.

### Both fleets at 16 spacecraft, full twilight demand

The mixed-fleet global report verified **28 bookings and 560 seconds** of service. All 16 spacecraft passed final horizon and resource checks. Of 4,173 eligible windows, the route selector proposed 1,520 in 0.182 s. Physical verification rejected 1,492 proposals and took 3,352.4 s, or 2.21 s per proposal. It consumed 303,108,273 callbacks, approximately 90,400/s. The report retained all 4,173 decisions, including 2,653 windows outside the proposed route.

The illumination fleet verified **56 bookings and 1,120 seconds**. All 16 spacecraft passed both final checks. Route selection took 0.277 s for 8,131 opportunities. Physical verification took 1,765.2 s for 2,222 proposals (0.79 s per proposal and 154,565,543 callbacks). Incoming path checks accounted for 2,050 first-attempt failures, followed by resource violations (70), kinematic transitions (36), terminal path checks (9) and tracking acceleration (1). The 126 resource reassessments averaged about four seconds across timelines of one to eleven activities. The two designs had identical demand and physical checks. The mixed fleet reached more costly resource checks and more often failed battery reserve, so proposal count alone does not explain the difference in callbacks.

| Phase or resource | Mixed | Illumination |
| --- | ---: | ---: |
| Preparation | 0.131 s | 0.132 s |
| Opportunity generation | 13.710 s | 20.640 s |
| Scheduling including final replay | 3,536.383 s | 1,948.225 s |
| Report publication | 1.148 s | 1.701 s |
| Total wall time | 3,552.470 s | 1,971.853 s |
| Peak child RSS | 1,728.3 MiB | 2,358.7 MiB |
| Trajectory / opportunity spool (bytes) | 16,135,808 / 4,178,992 | 16,135,808 / 8,146,511 |

Mixed-fleet first-attempt failures comprised 1,227 incoming path checks, 97 terminal path checks, one activity path check, 147 resource violations and 20 kinematic transitions. The 175 resource reassessments took 694 s combined. Mean times for timelines of one, two and three activities were 4.00, 3.89 and 4.01 s (52, 57 and 59 samples). Lengths four and five had six samples and one sample respectively. The nearly flat cost across lengths one to three is consistent with work dominated by the full-day horizon. The trace did not time each proposal by its final decision, so the remaining 2,658 s cannot be assigned to incoming-path failures.

| Mixed 16 digest | SHA-256 |
| --- | --- |
| Report stream | `98ad370a9f3d0930e3e5331765788e56a4e9aae9d4b27b229fdc68890d4c2286` |
| Schedule | `a37818e18d3e8a636523a971bc724344fcad14efca97e4b9f5da3a85b74f3ec3` |
| Physical evidence frames | `62806097ae8b3dfd28913103137e3d3737a89231bdcef69e6321ede5cdce470c` |

| Illumination 16 digest | SHA-256 |
| --- | --- |
| Report stream | `448681c92d420c83e0efa09812922dbffb0c7d8b777e787bdf4e432248a86426` |
| Schedule | `7e7cf6e70365c5bb5b5da695c3ca717d2ae5bca7247092c9dd0dafb03f31fd7e` |
| Physical evidence frames | `f07702a5a8917aaf9bb7bc081a97476279c0fa0a67f09d0b77fc6e7d67392018` |

If the full-demand proposal count grows linearly with fleet size and physical checks keep the measured mean cost, 64 spacecraft would take about 3.7 hours in proposal verification alone. Finite shared demand can change the proposal count. The 64-spacecraft global variant uses `--reduced-demand`. All 2,000 sites retain their visibility windows, but only site indices 0 and 1 in each block of 16 carry positive demand. That gives 250 active sites, evenly split between morning and evening, with 10,000 seconds of total demand. The bounded driver retains the full 80,000 seconds of demand.

### Mixed fleet at 64 spacecraft, reduced twilight demand

The 30-minute run reached route selection after 51.049 s and selected 351 proposals in 0.219 s. At the last snapshot it had evaluated 276, provisionally selected 10 and rejected 266. It had used 164,825,984 replay callbacks over 1,740.633 s of physical verification. First-attempt rejections comprised 153 incoming path checks, 108 resource violations, four terminal path checks and one incoming kinematic transition. Peak child RSS was 974.4 MiB. At the deadline, the trajectory and opportunity spools occupied 64,543,232 and 13,033,693 bytes. The run ended before final replay, leaving verified service and final digests unknown. At the measured pace, the 351 proposals would take approximately 37 minutes to evaluate, before final replay and publication.

The two-hour retry completed in **3,136.673 s**, verifying **15 bookings and 300 seconds**. All 64 horizon checks passed. Resource checks passed on 61 spacecraft, including every spacecraft with a booking, and found violations on three unbooked spacecraft. Of the 12,987 opportunities, the selector proposed 351 in 0.223 s. First-attempt rejections comprised 185 incoming path failures, 143 resource violations, six terminal path failures, one activity path failure and one incoming kinematic failure.

Physical verification took 2,373.036 s and 224,955,305 callbacks, about 641,000 callbacks and 6.76 s per proposal. Mixed-16 used 199,000 callbacks and 2.21 s per proposal. Callback throughput was similar (94,800 versus 90,400/s). At 64 spacecraft, 45 proposals per 100 reached resource assessment versus 12 at 16. For each insertion the evaluator filters the schedule to the proposing spacecraft and checks that spacecraft’s timeline. Other spacecraft receive their final horizon and resource checks after candidate evaluation. Fleet size, active demand and proposal mix all differ between these measurements.

The retained first-attempt evidence identifies the main resource failure behind the 45-versus-12 comparison. In mixed-64, 141 of 143 resource rejections crossed battery reserve during an incoming transition hold: 128 in umbra and 13 in sunlight. The other two occurred during slew cruise. Those holds allowed 2,589–85,984 s of waiting after subtracting the required maneuver time (median 43,389 s). Illumination-64 had 15 such holds among 16 resource rejections, all in umbra. The baseline charged 100 W in reflecting maneuver mode throughout these waits. The power-aware fleet-day study uses 20 W optically blocked standby when the switching windows and dwell fit. In the matched mixed-64 run, resource rejections fell from 143 to one. Final replay supported all 64 spacecraft and all 161 bookings, up from 15 bookings on the baseline.

Only five of the 143 mixed resource rejections involved the three spacecraft that also failed while idle. In the final standby hold, demo-20 and demo-58 first crossed battery reserve in umbra, and demo-51 crossed it in sunlight with a panel incidence cosine of 0.0044. The baseline idle panel pointed along the sunward orbit normal. At the epoch, **310 of 6,000 mixed members and zero of 6,000 illumination members** have absolute solar beta angle below 3°, a proxy for nearly edge-on panel illumination. In the revised run demo-20 served five bookings. Demo-51 and demo-58 remained idle. Their respective minimum margins above the 8 Wh reserve were 11.10, 26.40 and 22.51 Wh.

| Mixed 64 retry measurement | Result |
| --- | ---: |
| Preparation | 0.140 s |
| Opportunity generation | 51.186 s |
| Scheduling including final replay | 3,081.405 s |
| Publication | 2.869 s |
| Peak child RSS | 953.8 MiB |
| Trajectory / opportunity spool (bytes) | 64,543,232 / 13,033,693 |

| Mixed 64 digest | SHA-256 |
| --- | --- |
| Report stream | `f0e6fbe365588c3b029aef4388cddd00b27b3a02c157744c2d5ac3a4b9072004` |
| Schedule | `32f4a2606dde56beec6b7cf1fb2f5d71b081f7c4c3224d365746c900d987bb52` |
| Physical evidence frames | `5b5404184fc5982b3050474de47a314eefd266875e25fd1e8006a72141728f3c` |

### Illumination fleet at 64 spacecraft, reduced twilight demand

The global report verified **23 bookings and 460 seconds of service** across the 250 active sites’ combined demand of 10,000 seconds. All 64 spacecraft passed final horizon and resource checks. Discovery found 31,381 windows across the full 2,000 sites. Route selection took 0.458 s and proposed 350 bookings. Physical checks took 913.293 s and 85,287,189 callbacks. The 327 first-attempt rejections comprised 302 incoming path violations, 16 resource violations, five incoming kinematic failures and four terminal path violations.

| Measurement | Result |
| --- | ---: |
| Preparation | 0.143 s |
| Opportunity generation | 72.979 s |
| Scheduling including final replay | 1,615.805 s |
| Publication | 5.111 s |
| Wall time | 1,695.142 s |
| Peak child RSS | 975.3 MiB |
| Trajectory / opportunity spool (bytes) | 64,543,232 / 31,429,590 |

| Illumination 64 digest | SHA-256 |
| --- | --- |
| Report stream | `7c54876bd08eef15b2f5e0f1a273b1d78c2ae4a58fa2d050c70d7d5dc391c2b8` |
| Schedule | `0ef0d7638c6947ad593ef016d85078881dc0b24d137c6a454db4491a446088bf` |
| Physical evidence frames | `3c57fbe8d7c03382e902a6debd843083310bab2251d83ed47157fdc2c40374e2` |

### Bounded verified service at full twilight demand

The bounded mixed-16 run found the same 4,173 opportunities as the global driver. It verified **one booking for 20 seconds** out of 80,000 seconds requested. The global driver credited 560 seconds on the same inputs. The bounded driver used 129 trials (one accepted, 128 rejected). Every spacecraft stopped at its eight-repair limit. The run had no separate trial cap.

The bounded illumination-16 run verified **20 bookings for 400 seconds** from 8,131 opportunities. It accepted 20 trials and rejected 128. All 16 spacecraft reached the same eight-repair limit. The global planner credited 1,120 seconds on the identical illumination workload.

| Bounded 16 measurement | Mixed | Illumination |
| --- | ---: | ---: |
| Preparation | 0.139 s | 0.139 s |
| Discovery and setup | 19.008 s | 22.092 s |
| Scheduling wall time | 78.730 s | 261.415 s |
| Report sizing | 0.137 ms | 0.176 ms |
| Planner / process wall time | 81.497 / 82.05 s | 265.785 / 266.33 s |
| Peak process RSS | 932.2 MiB | 1,133.9 MiB |
| Trajectory spool | 16,135,808 bytes | 16,135,808 bytes |
| Replay evaluations | 22,277,741 | 56,575,564 |

Discovery and scheduling overlap in this driver. Each worker consumes its asset’s opportunities directly, without a global opportunity spool. Report sizing measures the compact summary before the benchmark writes its JSON result.

| Bounded mixed 16 digest | SHA-256 |
| --- | --- |
| Science summary | `90d3b55b6d990ba0c37a347e8c27ba03ca2ae213ab5d3dd3f7458aee1e1f3eef` |
| Schedule | `30fe39a0de22a0ba234f3747392d93412080a0e6cd18e74a06575584f58133cf` |
| Physical evidence | `1e1c3703396b78d2b0fee6eecd6c9ace20438a04537c0fc69b5bd8fd9b9b82ce` |

| Bounded illumination 16 digest | SHA-256 |
| --- | --- |
| Science summary | `3787d222ab91d583509ac75df7372d607693ec8cbde01935b857b98b315cc0b3` |
| Schedule | `dfc7ff986450a568c4e69a148d82bbe7431d6499c357da8def1056f579a13d97` |
| Physical evidence | `e832c31f8410af9f0c886064c09c7f567cf9af2456a88cb14ea1dc7157f9695d` |

### Bounded verified service at 64 spacecraft

With full demand, the mixed fleet verified **18 bookings and 360 seconds**, compared with one booking and 20 seconds at 16. The 64-spacecraft run found 12,987 opportunities and completed 530 trials, with 18 accepted and 512 rejected. Every spacecraft reached the eight-repair limit. It used 94,424,191 replay evaluations.

With the same demand and repair limit, illumination-64 verified **107 bookings and 2,140 seconds** from 31,381 opportunities. It accepted 107 trials and rejected 512. Every spacecraft reached its repair limit. The run used 249,183,862 replay evaluations.

| Bounded 64 measurement | Mixed | Illumination |
| --- | ---: | ---: |
| Preparation | 0.146 s | 0.149 s |
| Discovery and setup | 78.982 s | 91.294 s |
| Scheduling wall time | 338.720 s | 1,071.123 s |
| Report sizing | 0.242 ms | 0.319 ms |
| Planner / process wall time | 341.522 / 342.10 s | 1,075.671 / 1,076.27 s |
| Peak process RSS | 892.8 MiB | 1,312.9 MiB |
| Trajectory spool | 64,543,232 bytes | 64,543,232 bytes |

| Bounded mixed 64 digest | SHA-256 |
| --- | --- |
| Science summary | `3f9f5c62ce489fe7d9d951526956febba736e8bcf3c4b2a08b1a4660827d7531` |
| Schedule | `55e1a5389937a52c34d3f5277e43509e419c0bc8c8614872ef23b53aa782a91d` |
| Physical evidence | `c0c521ed3737388b2fa7d40f7966b11e20264bbfaeb7cd84c80614fed35f750b` |

| Bounded illumination 64 digest | SHA-256 |
| --- | --- |
| Science summary | `f0c35667ca096680596fa48e7e5dfd839da321d844a54fede2bf29b0921358fb` |
| Schedule | `de37044e51f682d175cd7ff9a069e6ba8442cd6a51f68590150d931b5ff187db` |
| Physical evidence | `27d52eb78255cb3581d24542b66fefedb6f65f8cc1b677337c8ed879dd9c6518` |

See the [complete fleet days](#complete-fleet-days-at-6000-spacecraft) for the full twilight search.

## Historical screening and scheduling experiments

The following performance comparisons used the earlier synthetic geometry unless a distinct fixture is identified. They isolate changes to screening, replay, storage and publication on those inputs. Their rates and science digests describe those experiments only.

## Measured capacity

On an Apple M1, the following single-VM runs used 25 distinct requests. Times are single observations rounded to seconds. Discovery is part of total planner time. RSS uses decimal GB and includes report verification. Failed runs stop at different stages, so their peak memory does not estimate the memory required to finish.

| Spacecraft | Exhaustive planner | Screened planner | Discovery, exhaustive → screened | Peak RSS, exhaustive → screened | Pairs excluded | Windows / scheduled |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 124 s | 18 s | 115 → 8 s | 1.16 → 0.88 GB | 2,356 / 2,500 | 34 / 3 |
| 250 | 320 s | 48 s | 293 → 19 s | 2.02 → 1.95 GB | 5,886 / 6,250 | 81 / 3 |
| 500 | Admission limit | Path budget | Screened discovery 39 s¹ | — | — | — |
| 1,000 | Admission limit | Path budget | Screened discovery 81 s¹ | — | — | — |

¹ OTP discovery call time on failed runs. Exhaustive admission charges 251 samples × 25 requests per spacecraft and first exceeds three million at 479 spacecraft for this fixture. Screening admitted both larger runs. At 100 and 250, screening reduced event evaluations from 8,708,942 to 520,862 and from 21,772,954 to 1,316,409. The deterministic hashes matched exhaustive results for windows, activities, selection decisions, remaining resource budgets and the complete attitude and resource report. Excluded requests carry a visibility proof, so their explanations can differ.

## Reusing identical Sun checks

Set `"reuse_sun_checks": true` inside the study's `path_constraints` object, or append `--shared-sun` to the benchmark command. During the final horizon pass the planner can share up to 8,192 exact results for the built-in campaign Sun-angle rule across assets. Each hit requires the same epoch, attitude quaternion, rule ID, axis and angular limits after checking the state domain. Cache misses consume the existing budget. Path reports count actual rule evaluations.

With both options enabled, 500 spacecraft completed in 136 s of planner time with peak RSS of 3.19 GB. Discovery took 43 s and scheduling took 89 s, including 48 s of final resource replay. The run excluded 11,748 of 12,500 pairs, found 162 windows, scheduled four activities and consumed 744,534 path evaluations. Resource replay reported supported. The final horizon check reported 298 supported and 202 violated spacecraft. This measures capacity to finish the analysis, including reporting violations.

At 1,000 spacecraft, the same two options exhausted the one-million path-evaluation budget before final resource replay. The run stopped after 124 s and peaked at 2.58 GB RSS. The largest completed refined size with screening and shared Sun checks alone was 500. The exact cutoff between 500 and 1,000 and the capacity of other request geometries remain unmeasured.

## Path evaluations at 1,000 spacecraft

Run the benchmark from the package directory to count uncached rule invocations by phase, including a run that stops at the budget boundary.

```sh
MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 1000 --screen --shared-sun --profile-path
```

| Callback | Scheduling before final horizon | Final horizon | Total charged |
| --- | ---: | ---: | ---: |
| Body-limb angle | 57,319 | 413,513 | 470,832 |
| Reflected beam | 57,319 | 413,512 | 470,831 |
| Sun angle | 57,319 | 1,001 | 58,320 |
| Service-mode compatibility | 17 | 0 | 17 |
| **Total** | **171,974** | **828,026** | **1,000,000** |

These are invocations through the point of exhaustion with 25 distinct requests. The remaining horizon work was never reached. Resource replay had zero calls to its final pass. The two geometry rules together consumed 94.2% of the entire allowance. Every reflected-beam invocation used the reflecting mode, so caching the blocked-mode result would save zero calls here. Their counts show the pressure on the evaluation budget. They do not measure CPU time spent in each rule.

The profiler traces actual callbacks for the benchmark fixture in the planner process and uses entry into the final horizon pass as the phase boundary. Checks served from cache generate no callback. With ordinary path profiling the VM sends function arity and a classification tag to the tracer. The optional beam-outcome profile also inspects the returned checks from the reflected-beam rule. The six-spacecraft control reconciled all 11,089 invocations to the planner's own count, with identical schedule, decision and physics hashes with tracing enabled and disabled.

## Fixed-attitude body-limb intervals

Add `--limb-intervals` to the attitude CLI to enable compact refined discovery and limb evidence. The library options are `include_samples: false, refined_screen: true, limb_intervals: true`. For the scaling fixture run the following from the package directory.

```sh
MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 1000 --limb-intervals --shared-sun --profile-path
```

When whole-hold certification is unavailable, the final horizon pass can still examine a generated terminal hold with zero angular velocity and acceleration. It uses inertial position enclosures from the same fixed-anchor J2 sampler as discovery. For a position ball of radius `d` centered at distance `r`, the direction to nadir stays within `asin(d/r)` of its center direction. The apparent Earth radius lies between `asin(R/(r+d))` and `asin(R/(r-d))`, where `R` is the reference body radius. A block must stay outside the body. Both clearance bounds, padded outwards, must fall strictly inside the rule's configured limits.

A certified sample's limb rule carries a zero-based `interval_proof_index` into its terminal path evidence's `limb_interval_proofs`. The record gives the time interval, fixed quaternion, position enclosure and clearance bounds in degrees. At each sample the planner verifies the position is in the enclosure, the attitude matches and the environment is available. Other rules keep their original cadences. Every first unsupported sample retains the exact rule metrics and margins, including when a different rule caused the issue. Slews, uncertain blocks, saved motion phases and full-detail runs keep sampled limb evidence.

The 1,000-spacecraft run completed under the one-million path-evaluation budget. It charged 815,261 callbacks, including 16,329 final-horizon limb calls and 625,957 final-horizon reflected-beam calls. Discovery found 275 windows and the planner scheduled five activities. Horizon status was supported for 609 spacecraft and violated for 391. Resource replay completed with supported status. The verified M1 run took 377 s of planner time, including 238 s in final resource replay, and peaked at 3.40 GB RSS including benchmark verification. These are observations of this fixture and runtime load.

In the 100-spacecraft case the window and schedule hash matched the original exhaustive run, with the same 59 supported and 41 violated horizon results. The grazing regression constructs a block whose endpoints pass and whose interior violates the lower clearance limit. At all three configured sampling cadences the optimized path reports the exact original first-issue sample, including the precise margins for a second limb rule certified elsewhere in the same block.

At 500 spacecraft, enabling limb intervals with shared Sun checks reduced path callbacks from 744,534 to 446,863 (40%). Windows, schedule, decision hashes, horizon status counts and resource status matched the shared-Sun baseline. Both runs took approximately 136 s; peak RSS observations were 3.19 GB before and 2.55 GB with interval evidence. Runs were measured under varying host load.

## Resource replay cache scaling

The contact-search cache now indexes each entry by spacecraft ID, model ID and horizon endpoints. It compares the exact state-sampler function within that entry and writes the cache only on a miss. Previously each map lookup and write hashed a function that captured the fleet's trajectory data. Different samplers and horizons still get independent results, including when a contact search reports unknown coverage.

The following observations use the same 25-request fixture, shared Sun checks, limb intervals and path profiling. Replay is included in total planner time. The baseline is the earlier run without additional resource timing probes. Measurements were taken under varying host load.

| Spacecraft | Replay before | Replay after | Planner before | Planner after |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 4.0 s | 2.5 s | 16.8 s | 29.5 s |
| 500 | 66.3 s | 12.9 s | 135.9 s | 99.8 s |
| 1,000 | 237.6 s | 30.8 s | 377.1 s | 172.8 s |

At all three sizes the complete attitude and resource report hash, schedule hash, decision hash and path evaluation counts matched the baseline. At 1,000 spacecraft peak process RSS was 3.48 GB versus 3.40 GB in the earlier run, including report hashing. Opportunity discovery took 90.6 s in the optimized run.

A separate baseline run used temporary per-process elapsed-time probes inside final replay. Map work includes both fetch and insertion. Columns cover the measured stages and omit other replay work. All times are seconds.

| Spacecraft | Cache operations | Boundary search callback | Model input | Model step callback | Model report projection | Total replay |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 1.58 | 0.11 | 0.36 | 1.32 | 0.56 | 3.89 |
| 500 | 63.92 | 0.73 | 2.18 | 9.52 | 3.25 | 81.04 |
| 1,000 | 214.12 | 1.30 | 4.34 | 15.76 | 6.87 | 245.43 |

## Opportunity discovery and callback metadata

A 100-spacecraft call-time profile recorded 4.73 s in JSON input normalization across the benchmark. Inspection showed that the event scanner validated scalar values and normalized metadata a second time on successful calls. The scanner now reuses the validated result from `EventSearch.Function.call/2`. The callback boundary still enforces numeric, metadata and resource limits. Sampling, cache identity, accounting and contradiction audits use the same rules as before.

For 1,000 spacecraft, discovery took 138.1 s before and 124.1 s after the change. Total planner time was 229.0 s before and 213.9 s after. The two VMs shared the host during this comparison, so use these numbers as a paired observation. Earlier timings from a different host load are listed above. The full per-pair analysis hash, schedule and decision hashes, and complete attitude and resource report hash matched. Both runs performed 5,769,891 opportunity evaluations.

The benchmark emits `analysis_sha256` by feeding the deterministic encoding of each pair's analysis, in report order, into SHA-256. This includes the retained discovery evidence for failed requests and avoids allocating a serialized copy of all analyses at once.

Four consecutive single-VM runs at 100 spacecraft gave baseline discovery times of 7.38 and 7.19 s, bracketing optimized runs of 6.86 and 7.02 s. Mean discovery time fell by 4.7%. The same hashes and counts matched across all four runs.

## Reflected-beam capacity during terminal holds

The 1,000-spacecraft control with limb intervals and shared Sun checks made 625,957 exact reflected-beam callbacks during final horizon checking. A separate finest-cadence count grouped consecutive samples within the same spacecraft's terminal hold. A callback can be reused across cadences; the two counts measure different things.

| Exact outcome | Final-horizon callbacks | Finest-cadence hold samples |
| --- | ---: | ---: |
| Cone misses Earth | 411,458 | 409,029 |
| Cone clears the exclusion-region bound | 83,686 | 83,083 |
| Region is below the horizon | 67,058 | 66,621 |
| Solar disk fully occulted | 63,755 | 63,235 |

The 409,029 observed cone-miss samples formed 445 runs, with a median duration of 248 s. To collect both counts for the control, run the following from the package directory.

```sh
MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 1000 --limb-intervals --shared-sun --beam-outcomes
```

Use `--beam-intervals` on the attitude CLI or benchmark to enable compact proofs for cone misses. This also enables limb intervals and compact refined discovery. For the library, add `interval_checks: ["reflected_beam"]` to the existing limb-interval options. Reproduction at the larger size uses the same model, sampling cadences, integration tolerances and one-million path-evaluation allowance.

```sh
MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 2000 --beam-intervals --shared-sun --profile-path
```

For a fixed terminal attitude, reflection preserves angular distances between incoming directions. Within a single campaign interpolation bracket, the normalized Sun direction stays on the minor arc between its endpoint directions. The planner subtracts a conservative angular drift allowance from the lower axis-to-limb clearance bound for each trajectory block. The result must strictly exceed the cone half-angle plus the rule's numerical guard. Unknown back-face behavior, changing attitude, a hold spanning a campaign knot, or insufficient clearance leave the rule on the sampled path.

Certified samples reference the record in `terminal_path_evidence.beam_interval_proofs` using `beam_interval_proof_index`. These records establish that the cone cannot reach Earth during the covered hold. The full evaluator still supplies all rule checks and metrics for an unsupported sample. The opt-in proof changes the representation of supported samples; the exact sampled path remains available for ray and margin diagnostics.

With beam intervals enabled at 1,000 spacecraft, total path evaluations fell from 815,261 to 363,478. Exact final-horizon beam calls fell from 625,957 to 174,174. Some certified blocks would previously have reported occultation first. The certificate proves that even a reflected cone misses the body. The analysis, schedule and decision hashes matched, as did the 609 supported and 391 violated horizon results and supported resource status. At 100 spacecraft an independent comparison matched every horizon outcome and first-issue record at every cadence, all transitions, the full resource report and the schedule.

At 2,000 spacecraft the control stopped at exactly 1,000,000 path callbacks before final resource replay. Beam intervals allowed the entire path pass to finish with 655,589 evaluations. Final resource replay then exhausted its separate 1,000,000-evaluation allowance. The run took 316 s to that stopping point and peaked at 5.60 GB RSS. The full refined planner therefore still has a resource-capacity limit on this fixture. For scale, a fully covered 250-second battery replay uses at least 650 integration intervals per spacecraft across its 10 s, 2 s and 0.5 s cadences, before zero-duration initial checks and additional segment or contact boundaries.

A 1,400-spacecraft run finished in 202 s of planner time and peaked at 4.63 GB RSS including benchmark verification. It found 322 opportunities and scheduled five activities. It used 426,890 path and 920,024 resource evaluations. Resource replay reported supported; horizon results were supported for 887 spacecraft and violated for 513. This is the largest completed refined run in this sweep. The exact cutoff between 1,400 and 2,000 remains unmeasured.

## Battery reserve on idle spacecraft

The attitude CLI and refined benchmark accept `--idle-battery-bounds`. The library option is `idle_battery_bounds: true` with compact refined screening and limb intervals enabled. The default produces sampled battery evidence at every configured cadence. The flag keeps trial activities and final scheduled timelines on that replay path. It applies only to the built-in ideal battery and fixed solar panels on eligible, entirely idle terminal timelines.

The planner first subtracts the maximum possible discharge over the horizon. If that clears reserve, the proof needs no sunlight credit. For tighter reserves it encloses each propagated anchor interval in a position ball. The bound credits full sunlight only when every ray from that ball to the solar disc clears Earth. These motion balls are the sole source of sunlight credit. Contact-search events still define the replay grids. Possible umbra and penumbra receive zero generation. Eroding each lit interval by the largest actual midpoint-to-edge time covers the midpoint sampling used by all configured replay cadences.

For each fixed pose, the panel projection uses a lower bound on the normal's dot product with the spacecraft-to-Sun vector along the cached ephemeris chord. The calculation uses the maximum possible Sun distance, the prepared effective area of each panel, the array input limit and bus efficiency. Moving phases receive zero generation and incur their declared loads. The battery integrates these power bounds in time order with charge and discharge efficiency, power limits and capacity clipping. The minimum energy must exceed reserve after the roundoff allowance. The entire timeline uses sampled replay if it contains a non-canonical or remapped phase. Incomplete contact searches, unresolved grids, missing inputs and inconclusive bounds also use sampled replay.

Each proof consumes one resource evaluation. The battery row carries `reserve_certificate` with the covered interval, load and generation assumptions, energy bounds and guaranteed reserve margin. Its empty cadence list distinguishes a proof from measured extrema and endpoint states. Use default replay when exact sampled charge or a revision state is required.

At 100 spacecraft, the bound reduced resource evaluations from 67,424 to 4,083 (94%). All 97 certificates enclosed the minimum and maximum stored energy at every reference cadence. The analyses, schedule, decisions, horizon evidence and scheduled battery rows matched.

At 2,000 spacecraft, the refined planner completed with 8,645 resource evaluations, including 1,995 idle certificates. The earlier run exhausted one million resource evaluations before completion. The completed run took 283 s of planner time, including 161 s in opportunity generation, and peaked at 4.66 GB RSS including report verification. Final resource verification took 4.54 s of profiled call time. It found 350 opportunities, scheduled five activities and used 655,589 path evaluations. Resource status was supported. The horizon check independently reported 1,476 supported and 524 violated spacecraft. This measures a 250-second synthetic study with 25 requests.

```sh
/usr/bin/time -l env MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 2000 --beam-intervals --shared-sun --idle-battery-bounds --profile-path
```

### Full-day idle controls

Both 64-member fleet prefixes ran with empty schedules. They include all ten shells. Every member certified, and its lower bound was below the sampled minimum at each of 10, 2 and 0.5 seconds. The separation below is the lowest replay energy across those cadences minus the certified floor. These deterministic prefixes cover the design geometries but do not establish a hit rate for the remaining fleet members.

| Design | Shell | Certified / tested | Smallest separation (Wh) | Largest separation (Wh) |
| --- | --- | ---: | ---: | ---: |
| Illumination | twilight-560 | 16 / 16 | 1.20 | 14.65 |
| Illumination | twilight-600 | 16 / 16 | 1.19 | 14.50 |
| Illumination | twilight-640 | 16 / 16 | 1.18 | 14.52 |
| Illumination | twilight-680 | 16 / 16 | 1.18 | 12.68 |
| Mixed | high | 8 / 8 | 1.00 | 2.45 |
| Mixed | low | 9 / 9 | 0.84 | 1.93 |
| Mixed | mid-a | 17 / 17 | 0.96 | 8.62 |
| Mixed | mid-b | 12 / 12 | 0.98 | 6.55 |
| Mixed | mid-low | 14 / 14 | 0.99 | 3.15 |
| Mixed | polar | 4 / 4 | 1.32 | 1.43 |

Mean wall times per idle member on the development host are shown below. The certificate timer includes traversal of the actual cadence grids to measure midpoint erosion. Contact search and grid construction run in both modes. The horizon column measures the separate path check in this all-idle experiment.

| Design | Mode | Contact search (s) | Grid construction (s) | Certificate (s) | Sampled model replay (s) | Final resources (s) | Horizon (s) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed | Replay | 0.310 | 0.028 | — | 4.509 | 4.847 | 8.910 |
| Mixed | Bound | 0.343 | 0.029 | 0.044 | — | 0.417 | 8.584 |
| Illumination | Replay | 0.270 | 0.024 | — | 3.591 | 3.885 | 7.179 |
| Illumination | Bound | 0.251 | 0.022 | 0.032 | — | 0.306 | 7.129 |

Before the [stationary idle horizon check](#stationary-idle-horizon-verification), a separate trace of mixed demo-51 recorded 445,418 body-limb and 445,418 blocked-beam callbacks in final horizon verification, with no sampled Sun-angle callbacks. The path cadences were 5, 1 and 0.25 seconds. The final horizon pass requests interval proofs for the terminal hold. Beam interval proofs require a reflecting mode, while this spacecraft declares blocked optics in standby. The limb proof uses 16-anchor motion balls and requires the entire ball to lie above Earth's surface. At 30-second anchor spacing, a full block spans 480 seconds, and its position spread exceeds the orbital altitude. Each affected rule therefore falls back to its sampled path. The trace counts callbacks and does not measure their individual CPU times.

### Paired fleet-day schedules

The same clean build ran with and without idle battery certification on an eight-core Apple M1 with Elixir 1.20.4 and OTP 29. Each pair used global verified scheduling, 2,000 twilight sites and a 24-hour horizon. The 16-member cases used full demand and the 64-member cases used 250 active sites. The timed driver enables the certificate by default. Pass `--no-idle-battery-bounds` for the control.

All four pairs produced identical schedules, selection decisions and individual spacecraft verdicts. All 71 unbooked spacecraft across the four runs certified, and every lower bound was below the corresponding replay minimum at every cadence. The all-resources column includes booked members, whose resource checks use identical code in both arms. Variation in their timings reflects host drift.

| Fleet | Bookings | Idle assets | Idle resources, replay → bound (s) | All final resources, replay → bound (s) | Wall, replay → bound (s) |
| --- | --- | --- | --- | --- | --- |
| Mixed 16 | 256 | 1 | 4.23 → 0.75 | 66.02 → 110.54 | 3,844.59 → 4,987.67 |
| Illumination 16 | 375 | 0 | 0.00 → 0.00 | 64.42 → 76.18 | 3,915.62 → 5,958.13 |
| Mixed 64 | 161 | 24 | 100.31 → 8.85 | 261.30 → 183.30 | 2,644.81 → 3,315.90 |
| Illumination 64 | 87 | 46 | 191.34 → 15.15 | 262.23 → 86.41 | 1,913.72 → 1,784.21 |

All four controls ran before the four enabled runs. Illumination-16 had no idle spacecraft and its wall time still rose 52%, so the wall deltas in this series cannot isolate the effect of certification. The planner checks final resources one spacecraft at a time after the horizon pass. At equal timing for the other stages, the measured idle-resource savings would reduce wall time by 91.46 s for mixed-64 and 176.19 s for illumination-64.

### Order-balanced 64-member wall times

A second host (eight-core Apple M1 Pro, Elixir 1.20.4, OTP 29) ran the four cases back to back in the order shown below. Each pair used the original 64-member inputs. A control recorded before the host change is excluded. Within each pair, schedules, selection decisions, horizon verdicts and model statuses matched. All 24 mixed and 46 illumination idle members certified with lower energy bounds at or below the control minimum at every cadence.

| Fleet | Mode | Idle resources (s) | Wall (s) | Load before (1, 5, 15 min) | Load after (1, 5, 15 min) |
| --- | --- | ---: | ---: | --- | --- |
| Mixed | Replay | 97.94 | 2,540.09 | 5.62, 7.75, 5.66 | 1.73, 2.30, 2.63 |
| Mixed | Bound | 8.16 | 2,538.85 | 1.73, 2.30, 2.63 | 2.10, 2.25, 2.39 |
| Illumination | Bound | 14.21 | 1,706.87 | 2.10, 2.25, 2.39 | 2.56, 2.46, 2.57 |
| Illumination | Replay | 191.41 | 1,913.26 | 2.56, 2.46, 2.57 | 2.45, 2.56, 2.66 |

Mixed saved 89.77 s in idle resources and 1.24 s overall (0.05%). The control started under higher host load, and the enabled run reached final horizon verification about 75 s later and spent another 11 s longer in that pass. Illumination saved 177.20 s in idle resources and 206.40 s overall (10.8%). The idle-stage reductions reproduced on both hosts. Each wall-time delta is a single observation that includes variation in other stages.

### Stationary idle horizon verification

Compact reference replay now builds an independent [fixed-pose certificate](attitude_planning.md#independent-idle-horizon-check) for an unbooked spacecraft's stationary terminal interval. The check uses the actual final attitude and mode. It reuses the standby proof algorithm and obtains its own trajectory enclosures. A single blocked-mode check covers the interior. The original mesh still determines the sample budget, moving prefix, phase edges and endpoints. Inconclusive proofs leave ordinary replay in place.

The control used production revision `3d560ebbd` on an Apple M1 Pro with Elixir 1.20.4 and OTP 29. Both designs used 30 s J2 anchors, shared Sun checks, the native path library, compact replay, the idle battery bound and 5, 1 and 0.25 s path cadences. The empty schedules yielded a single grid across unnamed phases. That grid bypassed the fixed-section batch kernel. Neither the 16-anchor limb check nor the reflecting-beam proof certified any intervals. Separate control traces for demo-51 in both designs recorded 445,411 scalar limb and 445,411 blocked-beam evaluations each. With certification, each trace recorded three limb calls and four blocked-beam calls, including the single evaluation for the proof. The path cache serves repeated boundaries.

Every one of the 128 spacecraft had supported horizon and resource verdicts in both runs. With the enclosure, each spacecraft retained three samples per cadence at the start, end of settling and end of day. The verifier skipped 449,275 of 449,284 requested samples and charged eight path evaluations. There were no fallbacks. The control ran four spacecraft at a time in one planner process. Its mean divides total stage time by spacecraft count. The certificate run timed each spacecraft separately. The differences in grouping, cache reuse and host load limit precise speed ratios.

| Design | Control mean (ms) | Certified mean (ms) | Certified median (ms) | Certified maximum (ms) | Mean proof preparation (ms) | Mean residual sampling (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed | 5,675 | 11.15 | 10.71 | 24.84 | 10.65 | 0.41 |
| Illumination | 5,718 | 10.81 | 10.43 | 24.61 | 10.32 | 0.40 |

For each shell we also selected the smallest absolute solar beta and longest estimated eclipse from its 6,000-member design. Beta is the angle of the Sun above the initial orbit plane. The duration is a selection proxy using a circular orbit at the initial radius and a cylindrical Earth shadow. The resource verifier uses its usual illumination model. The polar and twilight shells have no member below 3° in these manifests. All 19 distinct additional members certified. Each matched its own sampled control in horizon and resource status, first issues and total grid size at all three cadences.

| Shell | Prefix certified / tested | Minimum absolute beta (°) | Longest estimated eclipse (s) | Additional member numbers, beta / eclipse |
| --- | ---: | ---: | ---: | --- |
| Mixed high | 8 / 8 | 0.00003 | 2,134 | 463 / 463 |
| Mixed low | 9 / 9 | 0.21 | 2,132 | 3800 / 4739 |
| Mixed mid-a | 17 / 17 | 0.12 | 2,137 | 167 / 2893 |
| Mixed mid-b | 12 / 12 | 2.11 | 2,125 | 5619 / 677 |
| Mixed mid-low | 14 / 14 | 0.36 | 2,129 | 1795 / 2627 |
| Mixed polar | 4 / 4 | 14.09 | 2,111 | 353 / 4802 |
| Illumination twilight-560 | 16 / 16 | 54.73 | 1,505 | 273 / 1873 |
| Illumination twilight-600 | 16 / 16 | 55.46 | 1,431 | 274 / 1874 |
| Illumination twilight-640 | 16 / 16 | 55.31 | 1,395 | 1403 / 3963 |
| Illumination twilight-680 | 16 / 16 | 54.31 | 1,405 | 1644 / 3964 |

The bounded fleet-day control used 2,000 twilight sites, four workers, native path checks and up to eight repairs. Illumination had 186 and 664 bookings at 16 and 64 spacecraft. Mixed had 161 and 1,168. All 160 spacecraft records, schedule, science and physical digests, booking counts and credited seconds matched the production controls. Every spacecraft received a booking and no idle horizon counter fired. These runs check booked-path parity. The timing benefit above applies to idle spacecraft.

Use the [standby admission file](#reproducing-the-standby-comparison) and an extensionless native library path. Run each command in a fresh production VM from `packages/orbital_mission_reference`. Repeat with `--design illumination` and append `--no-idle-horizon-bounds` for sampled controls. The driver emits one JSON line per spacecraft, including geometry, first issues, stage counters and milliseconds.

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_idle_horizon.exs \
  --design mixed --assets 64 --admission "$ADMISSION" --platform-nif "$PLATFORM_NIF"
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_idle_horizon.exs \
  --design mixed --assets 6000 --member demo-463 --member demo-3800 \
  --admission "$ADMISSION" --platform-nif "$PLATFORM_NIF"
```

### Historical all-idle control

Multiplying the measured prefix means by 6,000 gives these serial estimates. Each row uses the idle battery bound. The resource times include contact search and grid construction. Discovery, scheduling, publication and booked timelines add work. The prefix hit rate is an assumption for this projection. Each unsuccessful enclosure adds preparation time before replay.

| Design | Horizon method | Horizon (s/member) | Resources (s/member) | Horizon (h) | Resources (h) | Combined (h) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Mixed | Sampled | 5.675 | 0.322 | 9.459 | 0.537 | 9.995 |
| Mixed | Certified | 0.0112 | 0.304 | 0.019 | 0.506 | 0.524 |
| Illumination | Sampled | 5.718 | 0.311 | 9.530 | 0.518 | 10.047 |
| Illumination | Certified | 0.0108 | 0.306 | 0.018 | 0.509 | 0.527 |

With stationary horizons certified, contact boundary search dominates these two stages. It averaged 0.254 s per mixed member and 0.253 s per illumination member.

## Local parallel opportunity generation

Use `--discovery-workers N` on the attitude CLI or refined fleet benchmark. The library equivalent is `Attitude.Reference.run!(mission, study, discovery_workers: n)`. One worker runs discovery in the caller and remains the default. The reference planner accepts 1 to 64 local workers. The sampled planner also supports remote BEAM nodes.

Workers search whole spacecraft timelines, including tracking lookback and event refinement. The coordinator selects the J2 anchor tables and visibility bounds for each shard before sending it. The output state cadence may differ from the integration anchor cadence. Each worker processes up to 16 spacecraft. At most one window of worker results waits for ordered collection. The coordinator restores the shared campaign scene in the returned model sessions, merges reports in original asset/request order, and runs scheduling and endpoint verification against the original fleet sampler.

The following comparison uses fresh BEAM VMs, 25 distinct requests, the same numerical controls and the same subsystem budgets. Use the opportunity-generation **wall time** for comparison. A coordinator-only call-time trace excludes worker execution. Peak RSS includes report verification.

```sh
/usr/bin/time -l env MIX_ENV=test mix run dev/benchmark_refined_fleet.exs 2000 \
  --idle-battery-bounds --beam-intervals --shared-sun --discovery-workers 4
```

| Spacecraft | Workers | Opportunity generation | Total planner | Peak RSS |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 1 | 6.46 s | 11.13 s | 0.71 GB |
| 100 | 2 | 3.78 s | 8.11 s | 0.64 GB |
| 100 | 4 | 2.78 s | 7.11 s | 0.66 GB |
| 2,000 | 1 | 152.45 s | 248.46 s | 4.96 GB |
| 2,000 | 2 | 87.70 s | 184.33 s | 4.85 GB |
| 2,000 | 4 | 54.47 s | 150.71 s | 4.68 GB |

At each fleet size, all three worker counts matched the serial hashes for pair analyses, opportunities and scheduling decisions, and the complete attitude and subsystem report. Each 2,000-spacecraft run found 350 opportunities, scheduled five activities and used 12,025,429 opportunity evaluations. Four workers reduced discovery wall time by 64% and total planner time by 39%. Scheduling took 87.4 s with four workers, including final horizon and subsystem checks. These are single measurements per configuration on the Apple M1.

During development, 100 spacecraft produced over 2,000 references to the same 8,311-byte campaign JSON binary in the coordinator after worker collection. The provider now copies the decoded strings once during load. This preserves the dataset digest and avoids charging a complete input file to the receiving process's binary heap for each provenance string sliced from it.

## Reusing exact environment values during scheduling

Spacecraft checked at the same UTC epoch use the same campaign Sun direction and Earth rotation. The scheduler now reuses successful environment lookups within one scheduling call. The cache matches the entire immutable campaign dataset and exact epoch, including its scale. A miss calls the original provider. The process retains at most 4,096 epochs and releases them on return or failure. Spacecraft-dependent geometry, feasibility checks, resource accounting and decision order still run normally.

A coordinator profile at 100 spacecraft recorded 213,641 requests to the campaign adapter. Before reuse, those calls took 2.21 s of profiled time. After reuse, 5,079 reached the underlying computation. This count includes coordinator work outside the scheduling cache. In the four-worker benchmark, scheduling dropped from 3.95 s to 2.14 s. Opportunity analyses, decisions and the full attitude and resource evidence matched the serially verified hashes at both 100 and 2,000 spacecraft.

At 2,000 spacecraft with four local discovery workers, the prior run took 87.4 s in scheduling, 150.7 s in the full planner and 4.68 GB peak RSS. Two runs with environment reuse measured 46.0 s scheduling, 122.5 s total and 5.26 GB peak RSS and 42.4 s scheduling, 105.2 s total and 5.57 GB peak RSS, respectively. Peak RSS includes report verification. All runs found 350 opportunities and scheduled five activities.

## Where the refined benchmark uses memory

Add `--profile-memory` to the benchmark command to collect process RSS for each stage. The benchmark uses an independent OTP trace session for phase boundaries and samples `ps -o rss=` approximately every 100 ms and at phase changes. The sampler measures the entire VM, including discovery workers. The phase identifies when pages were resident. Earlier stages can still own some of those pages. Short spikes can fall between samples, so use `/usr/bin/time -l` for the whole-run high-water mark on macOS.

For 2,000 spacecraft, four local discovery workers and the same 25 requests, the initial profile peaked during verification of the complete attitude report. In the planner, memory accumulated during the final horizon pass. The Sun rule already shared numerical evaluations across spacecraft, but closing each asset's report repeatedly converted the same native checks to report maps. The planner now performs this conversion when it inserts a result into the shared horizon cache. Reports retain a reference to that completed row and serialize to the same values.

The benchmark also used to construct one binary containing the entire attitude report for its SHA-256 check. The verifier now feeds the same deterministic external term bytes to SHA-256 in bounded groups of map entries. This change is confined to the benchmark.

| Peak RSS, decimal GB | Baseline | Shared Sun report rows | Shared rows and batched hashing |
| --- | ---: | ---: | ---: |
| Discovery | 1.37 | 1.44 | 1.43 |
| Candidate scheduling | 1.77 | 1.84 | 1.86 |
| Final horizon checks | 4.79 | 3.24 | 2.92 |
| Final resource checks and scheduling finalization | 4.84 | 3.43 | 3.81 |
| Attitude report hashing | 5.27 | 3.94 | 3.09 |
| Whole VM high-water mark from the OS | 5.27 | 3.94 | 3.85 |

Each column is a separate run with the scheduling epoch cache enabled. These runs locate the peak and measure the new reductions. They do not isolate the effect of enabling the epoch cache. All three matched the existing analysis, decision, window and physics hashes and the original evaluation counts. Serializing batches of up to 16 asset entries gave 11.6 s of benchmark time outside the planner, compared with 9.8 s at baseline and 41–42 s in two experiments serializing individual entries. The final planner run took 113.7 s, including 38.8 s in scheduling.

## Reusing campaign epochs during refined discovery

Each refined discovery shard now opens the same bounded campaign-environment cache used during scheduling. A serial run opens it for the discovery pass. Entries match the exact UTC epoch and immutable dataset, and the cache is released when the pass or shard returns. Each worker can retain up to 4,096 entries. Workers exchange no cache entries. This requires no additional planner options.

On the four-worker, 100-spacecraft fixture, instrumentation counted 89,472 campaign lookups across seven shards. The sum of the distinct epoch counts within each shard was 3,302. With reuse enabled, all 89,472 requests still ran and 3,302 reached the provider computation, a 96.3% reduction. Summed elapsed time inside that computation went from 1.216 s to 0.075 s across workers. These instrumented times are separate from planner wall time.

Four local workers ran the 2,000-spacecraft memory-profiled benchmark twice per configuration in fresh VMs.

| Run | Discovery cache | Discovery | Total planner | Sampled discovery peak RSS | Whole-run peak RSS |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Disabled | 59.29 s | 106.85 s | 1.35 GB | 3.14 GB |
| 1 | Enabled | 49.68 s | 96.88 s | 1.31 GB | 4.15 GB |
| 2 | Disabled | 53.95 s | 100.69 s | 1.49 GB | 2.95 GB |
| 2 | Enabled | 48.82 s | 97.60 s | 1.48 GB | 3.44 GB |

All runs matched the analysis, decision, window and physics hashes, found 350 opportunities and scheduled five activities. Each used 655,589 path evaluations against the one-million limit, and 8,645 resource evaluations. These runs measure the existing 2,000-spacecraft fixture.

## Certifying that all exclusion regions stay below the horizon

With `--beam-intervals`, a fixed terminal hold can now use a second proof when the existing reflected-cone clearance bound is inconclusive. The proof uses the same geodetic centres and scaled horizon as the sampled evaluator. It requires known back-face behavior, a reflecting mode and one validated campaign interpolation bracket. At runtime the sampled state must still match the certified attitude, time interval and position enclosure.

The [hold bound](attitude_planning.md#bounds-for-samples-and-fixed-holds) accounts for position uncertainty, arbitrary-axis Earth rotation and the surface distance of each disk. Every region must strictly clear the guard. Otherwise ordinary evaluation handles the block. A first unsupported sample still records the complete exact checks.

The existing beam-proof index can now reference method `all_exclusion_regions_below_horizon`. Its record gives the region count, minimum angular clearance over all region edges and maximum rotation allowance. To separate the two certificate types and count remaining callbacks, run the refined benchmark with `--beam-intervals --shared-sun --idle-battery-bounds --discovery-workers 4 --beam-outcomes`.

At 100 spacecraft with cone proofs already enabled, 8,275 of 18,741 remaining exact final-horizon beam callbacks returned `region_not_visible`. Adding the new bound reduced exact beam callbacks to 11,791, saving 6,950 evaluations. Some newly certified epochs previously returned a cone miss first, and some below-horizon samples still required exact checks.

At 2,000 spacecraft, exact final-horizon beam callbacks fell from 471,787 to 197,832. Total charged path evaluations fell from 655,589 to 381,634. Scheduling took 40.7 s before and 35.5 s after in these single profiled runs. The analyses, windows, activities and decisions matched. A separate per-asset comparison matched terminal motions, every cadence's coverage and first-issue record, and every tested sample's epoch, mode, scope, status and per-rule statuses. All 524 violated horizon outcomes remained visible. The complete physics report fingerprint changes because supported samples can now reference the new proof.

### Geodetic beam verification

The four-worker, 2,000-site twilight day used the production path, battery,
J2 and illumination kernels on an eight-core M1 Pro. Discovery checks
target visibility. Reflecting modes bypass the native hold kernel, so the
geodetic disk is evaluated by the Elixir path rule. The table compares the
former spherical beam rule with the [ellipsoid bounds](attitude_planning.md#geodetic-exclusion-regions).
Times at 16 are single runs. At 64 each design ran in control, candidate,
candidate, control order, with means shown. Wall time includes publication.
Certificate time sums worker milliseconds spent preparing beam proofs.

| Fleet | Bookings | Credited s | Wall s before → after | Certificate ms before → after |
| --- | ---: | ---: | ---: | ---: |
| Illumination 16 | 706 | 14,120 | 57.10 → 54.87 | 25.15 → 25.42 |
| Mixed 16 | 480 | 9,600 | 45.27 → 44.63 | 18.12 → 18.13 |
| Illumination 64 | 2,076 | 41,520 | 167.94 → 165.55 | 67.60 → 66.08 |
| Mixed 64 | 1,692 | 33,840 | 147.06 → 135.39 | 55.35 → 52.99 |

These runs produced no beam interval certificates. The small preparation
cost does not explain the wall-time change. Mixed-64 route work fell from
96.93 to 87.46 seconds, accounting for much of the difference. The two
candidate runs took 130.46 and 140.31 seconds, so the measured 7.9% change
is an observation on this host, not a transferable speedup estimate.

For a separate reflecting-mode microbenchmark, each pass evaluated 36,000
ticks over twelve Sun directions with a fixed observer at 7,000 km.
Averaging the seven-pass medians in opposite orders gave **3.01 → 2.33 µs**
for one region and **17.69 → 4.79 µs** for sixteen. A scaled solar-cone
test took 2.71 and 5.15 µs respectively. The cheaper inscribed-sphere
test can retain extra rays near the limb. Preparation moves centre
trigonometry outside the loop and hidden regions skip the ball calculation.

All four days preserved schedules, decision outcomes, spacecraft verdicts
and replay charges. Report and physical-evidence digests changed. Each
captured rule records the new model and ellipsoid. In illumination at
16 and 64, respectively, 229 and 908 existing first-issue ray coordinates
changed and one graze became a miss. On the same already rejected incoming
maneuver the 0.25 s grid still failed, with margin changing from −0.6070°
to −0.5369°. The 1 s grid now also fails at sample 17 of 51 (−0.3366°),
adding a witness to the request summary. Mixed at 16 and 64 changed 182
and 570 existing hit coordinates respectively. In each run 13 previously
occulted samples now report an invisible region and retain the reflected
ray metrics. These changes concern rejection evidence only.

The mixed timing change prompted a full 6,000-spacecraft day. Wall time was
739.19 s against 790.51 s for the saved production control, a single
comparison. Independent audit verified 2,864 bookings and 57,280 credited
seconds. All 6,000 horizon and resource verdicts, opportunity shards,
decision outcomes, schedules and 343,924,616 replay evaluations matched.
Besides the captured model and ellipsoid, 897 existing hit coordinates
changed and 99 incoming samples changed from full occultation to a hidden
region. No other decoded report fields changed.

## Indexing fixed sites during refined discovery

Compact reference planning with `refined_screen: true` builds one Earth-fixed spatial index keyed by geodetic latitude, longitude and ellipsoidal height in km. Requests at the same coordinates and height share a horizon calculation. Sites at different heights have separate spans. For each trajectory enclosure it queries the index for sites that could clear the horizon and merges consecutive candidate blocks per site. Each discovery worker receives only its spacecraft's bounds and candidate spans. Uncertified trajectories, unsupported models and unindexed sites fall back to ordinary discovery.

The event search retains every original scan cell touching a candidate span, including cells on either side of an exact grid boundary. Disjoint runs share one evaluation budget and the original state source for tracking lookback. The report records `searched_scan_intervals` when cells were omitted. Scalar events, failure examples and sample counts describe the searched portion of the request window.

Use `site_index: false` in the reference planner, or `--no-site-index` in the refined fleet benchmark, to compare against whole-pair screening. At 2,000 spacecraft and 25 sites with four discovery workers, whole-pair screening used 12,025,429 opportunity evaluations. Indexing partial windows reduced that to 10,002,090. All 350 opportunities and five scheduled activities matched, including their endpoints and window evidence.

In three consecutive runs on the same host (index off, on, off), discovery took 54.1, 50.4 and 67.0 seconds. Total planning took 100.3, 100.5 and 114.3 seconds. Peak process RSS was 3.13, 2.82 and 2.96 GB. The decision, window/schedule and physics digests matched. The analysis digest includes the changed scan evidence and evaluation counts.

## Sparse discovery and streamed evidence

From `packages/orbital_mission_reference`, use the following command to produce a summary report and a JSON Lines evidence file.

```sh
mix orbital.mission.attitude --study priv/studies/small_constellation_planning.json \
  --output-dir results --stream-evidence --discovery-workers 4
```

The report names its evidence file. Discovery records are ordered by input spacecraft, then by input request within each batch. The spatial index supplies candidate sites and time spans. All requests at each hit site are checked against their own time windows. Unsupported models, absent capabilities, activity segments, unindexed sites and unknown trajectory enclosures use ordinary pair analysis. Indexed exclusions contribute counts by request and spacecraft. Each evaluated candidate retains its detailed evidence in the stream. With typed admission the coordinator spools nonempty pairs for scheduling.

The J2 propagator writes lossless blocks of 64 ordered anchors to temporary files. Each sampler process caches its last block and can revisit either side of a block boundary for off-grid RK4 queries, tracking lookback and replay. The solver uses the original cadence and continuous propagation state. The logical output-state count still participates in admission. Blocks and temporary trial files are removed when a run returns or raises.

Library callers can pass `discovery_sink: :summary` or an arity-one callback with `refined_screen: true` and `include_samples: false`. `verification_sink` independently accepts the same choices for horizon and resource evidence. Discovery callbacks receive `asset_id`, `analyses` and `indexed_exclusions`. Verification callbacks receive `asset_id`, `section` and `evidence`. A callback returns `:ok` after taking ownership of the batch or `{:error, reason}` to stop. A slow callback backpressures the coordinator. At most one window of discovery workers is in flight. Multi-trial scheduling temporarily spools verification partitions and publishes only the chosen trial.

A failed library run can leave an acknowledged prefix in a caller-owned sink. Use a fresh staging destination per run, or upsert by run, section and spacecraft ID on retry. The CLI stages evidence under a partial filename, renames it after planning succeeds, and atomically replaces `report.json` last. A reader follows the filename in that report. Existing detailed mode remains available. Disk use scales with the ephemeris and any spooled trials, and live memory still includes the global opportunity set and proof indexes.

### Measured capacity

On 2,000 spacecraft, 25 sites and 250 seconds with four workers, the spatial index omitted 46,643 of 50,000 pairs. Both planners found 350 opportunities and scheduled five activities. All decision records and all 4,000 per-spacecraft horizon/resource partitions matched by deterministic digest. In a comparison that hashed those partitions, whole-VM peak RSS was 2.93 GB with detailed retention and 0.55 GB with sparse discovery and streamed verification. Discovery took 45.9 s and 52.5 s respectively. These are single-host observations. The streaming run trades additional disk I/O for lower memory.

With 100 spacecraft and 250 seconds, the following runs retained full verification on both sides to isolate discovery and anchor storage. Coordinator and worker memory are sampled BEAM process bytes during discovery. Worker memory is the sum for live discovery workers at each sample. Peak RSS covers the entire benchmark VM.

| Sites | Mode | Coordinator peak | Worker peak | Process peak RSS |
| ---: | --- | ---: | ---: | ---: |
| 25 | Detailed | 29.5 MB | 79.9 MB | 506 MB |
| 25 | Sparse | 5.1 MB | 13.5 MB | 283 MB |
| 100 | Detailed | 54.9 MB | 121.8 MB | 816 MB |
| 100 | Sparse | 12.1 MB | 30.6 MB | 430 MB |

Use `../orbital_bench/dev/benchmark_refined_fleet.exs` with `--sites`, `--duration-s`, `--profile-memory` and `--sparse` to reproduce the sweep. The separate `../orbital_bench/dev/benchmark_site_enumeration.exs` checks 2,000 sites independently of planner admission. With 32 spacecraft it matched the exhaustive ordered candidate set (4,107 of 64,000 pairs), visited 82,433 tree nodes and used 134,154 exact site checks versus 640,000 exhaustive checks. See the [complete fleet days](#complete-fleet-days-at-6000-spacecraft) for the 24-hour workload.

A separate time-horizon comparison used 32 spacecraft and 25 sites. At 250 seconds, detailed/sparse coordinator peaks were 6.7/2.2 MB, worker peaks were 50.5/7.7 MB and RSS was 302/256 MB. At 500 seconds, those pairs were 13.8/5.1 MB, 101.1/24.9 MB and 710/477 MB. Schedule and physics digests matched within each duration. Process RSS excludes filesystem cache outside the VM.

### Initial illumination scan at 2,000 sites

Disk-backed sparse reference discovery accepts up to 2,000 requests. The existing output-state and surviving-pair sample budgets still apply. The reference planner batches up to 32 initial illumination evaluations at one site. Each batch packs the position, normalized Sun vector and body rotation for up to 64 distinct current and lookback states. Scalar refinement and endpoint evaluation use the same geometry and optics. Model evidence still accounts for a substantial part of the work.

Run both modes from `packages/orbital_mission_reference` in separate VMs, using `--no-batch-scan` for the scalar control.

```sh
MIX_ENV=prod mix compile
/usr/bin/time -l env MIX_ENV=prod mix run --no-compile \
  ../orbital_bench/dev/benchmark_refined_fleet.exs 6 --sites 2000 --duration-s 250 \
  --sparse --beam-intervals --idle-battery-bounds --shared-sun --discovery-workers 4 --batch-scan
MIX_ENV=prod mix run --no-compile ../orbital_bench/dev/benchmark_illumination_scan.exs
```

On an Apple M1, three runs per mode gave these medians. Peak RSS includes the VM. The elapsed ranges overlap.

| Initial scan | Discovery | End to end (range) | Peak RSS |
| --- | ---: | ---: | ---: |
| Scalar | 11.00 s | 12.04 s (11.57–13.71) | 238 MiB |
| Batched Elixir | 10.55 s | 11.55 s (11.53–12.76) | 237 MiB |

All six runs excluded 11,249 of 12,000 pairs, charged 2,259,019 opportunity evaluations, found 97 opportunities and scheduled two activities. Decision, window/schedule and physics digests matched. Verification reported horizon violations on two spacecraft and supported resource status. The separate 301-sample benchmark compared complete ordered evidence for equality and timed nine warmed rounds including packing and evidence validation. Median scalar and batch times were 35.54 ms and 19.24 ms respectively. These measurements use the Elixir CPU backend.

### Discovery worker profile

Add `--profile-discovery` to the six-spacecraft, 2,000-site command above. The profiler polls local workers during pair analysis about every 5 ms. Each active stack observation has an outer phase and an inner cost category. Percentages describe worker samples, so concurrent work can contribute multiple observations per poll. Coordinator admission, blocked time and scheduling are outside this profile. Use separate unprofiled runs for wall time and peak RSS.

With the batched scan, 5,106 active worker observations attributed 71.3% to evidence validation, 16.7% to event cache/accounting, 3.7% to margin projection and checks, and 2.4% to illumination geometry/model code. Viewed by phase, the initial scan accounted for 45.5%, window midpoints for 41.2%, and scalar root refinement for 4.8%. Each phase includes its nested validation work.

The JSON resource-budget traversal now recognizes fully normalized evidence and returns it directly. It formats diagnostic paths on failure. Three fresh VMs per version on the same Apple M1 produced the following unprofiled medians for six spacecraft, 2,000 sites, 250 seconds and four workers.

| Measure | Previous | Reuse normalized evidence |
| --- | ---: | ---: |
| Discovery | 12.47 s | 6.57 s |
| End to end | 13.53 s | 7.50 s |
| Peak process RSS | 245 MiB | 225 MiB |

End-to-end times ranged from 13.06–13.83 s before and 7.43–7.68 s after. All six runs matched on the window/schedule, decision and physics digests, and charged 2,259,019 opportunity evaluations. Peak RSS ranges overlapped. In a separate profile after the change, validation still accounted for 53.6% of 2,821 samples, followed by cache/accounting at 28.1%.

Scalar illumination probes now return their raw model row to the opportunity adapter, which validates and normalizes the row before the event cache receives it. The standalone scalar model and opportunity adapter share the same physics. Models can opt into this path through `evaluate_raw/3`.

A fresh comparison on the same six-spacecraft, 2,000-site, 250-second case (three unprofiled VMs per version) reduced median discovery from 5.82 s to 5.16 s and median end-to-end time from 6.72 s to 6.06 s. Median peak RSS was about 228 MiB on both versions. The window/schedule, decision and physics digests and all 2,259,019 charged evaluations matched across both versions and a separate scalar-only scan.

### Checked margin cache

Event search now applies the complete-model check to each sampled scalar before retaining it for window and root audits. Nested callbacks can reuse the underlying scalar result. The check still consumes its own evaluation budget, and source gaps discovered by later functions participate in the final audit.

On the six-spacecraft, 2,000-site, 250-second sparse case, a diagnostic run counted function-cache entries at the end of each search and endpoint audit. Across all contexts, 1,026,167 of the original 2,152,613 entries paired a checked margin with an identical underlying result for the same function ID and state. The revised cache accumulated 1,126,446 entries. These are cumulative counts over the run.

Four unprofiled runs per version used fresh VMs, interleaved on the same Apple M1 with four workers and the batched scan enabled.

| Median | Before | After |
| --- | ---: | ---: |
| Discovery | 5.84 s | 4.86 s |
| End to end | 6.80 s | 5.80 s |
| Peak process RSS | 236 MiB | 227 MiB |

Discovery took 5.72–6.15 s before and 4.82–4.98 s after. RSS ranges overlapped. All eight runs and a separate scalar-only run matched on the window/schedule, decision and physics digests. Each charged 2,259,019 opportunity evaluations, produced 97 opportunities and scheduled two activities.

### Scaling from six to 32 spacecraft at 2,000 sites

Three fresh VMs per fleet size ran the same 250-second sparse workload on an Apple M1 with four discovery workers. The table reports medians. End-to-end time uses the benchmark's `elapsed_ms`, and peak RSS uses `/usr/bin/time -l`. Run from `packages/orbital_mission_reference` after `MIX_ENV=prod mix compile` and substitute `6` for the smaller fleet.

```sh
/usr/bin/time -l env MIX_ENV=prod mix run --no-compile \
  ../orbital_bench/dev/benchmark_refined_fleet.exs 32 --sites 2000 --duration-s 250 \
  --sparse --beam-intervals --idle-battery-bounds --shared-sun --discovery-workers 4
```

| Measure | 6 spacecraft | 32 spacecraft |
| --- | ---: | ---: |
| Discovery | 4.45 s | 20.66 s |
| Scheduling | 0.63 s | 12.18 s |
| End to end | 5.36 s | 34.09 s |
| Discovery share of end-to-end time | 83% | 61% |
| Peak process RSS | 216 MiB | 1,375 MiB |
| Pairs excluded by the spatial screen | 11,249 / 12,000 | 59,895 / 64,000 |
| Charged opportunity evaluations | 2,259,019 | 12,442,823 |
| Path-rule evaluations | 7,123 | 597,797 |
| Opportunities / activities scheduled | 97 / 2 | 493 / 11 |

The 32-spacecraft runs took 33.29–35.20 s end to end. All repeats matched the decision, window/schedule and physics digests within their fleet size. Verification reported supported resources for both sizes and horizon violations on two of six and 13 of 32 spacecraft. This workload measures 250 seconds of the 24-hour target.

Separate 32-spacecraft runs with `--profile-path` and `--profile-memory` reproduced the unprofiled digests. Candidate scheduling accounted for 595,880 path-rule calls (99.7%), including 198,612 each for body limb, Sun and reflected beam in reflecting mode. The final horizon added 1,917 calls. Sampled process RSS reached 249 MiB during discovery, 1,135 MiB during candidate scheduling and 1,259 MiB during the final horizon. These phase measurements include memory retained from earlier work. The next scheduling experiment is to measure how many candidate path samples repeat identical inputs across trials.

### Candidate path input reuse

A separate diagnostic on the 32-spacecraft case counted candidate lookups before the final horizon. For each of the three path rules, 328,504 lookups produced 198,612 callbacks and 129,892 existing cache hits (39.5%). Each callback had a distinct combination of asset, spacecraft state, pointing and mode within its rule. Dropping mode left 198,365 combinations. Dropping pointing as well left just 18,978 distinct asset/state pairs at 8,455 distinct epochs. The diagnostic compared exact BEAM terms and excluded the 44 service-mode calls. Its instrumentation was disabled for time and RSS measurements.

The reference attitude planner can reuse the trajectory state for the same sampler, asset and exact epoch across candidate attitudes. Its coordinator cache holds at most 4,096 successful samples and clears on reaching capacity before inserting another entry. Each sampler identity binds its anchors, body and integration step. Exiting the planning call releases the cache. Off-grid misses use the selected zonal step or cubic interpolation, and path rules still evaluate each distinct pointing and mode.

A coordinator diagnostic recorded 369,995 state-cache hits in 437,442 requests (84.6%). Three fresh VMs per version on the same Apple M1, with the same 2,000 sites, 250-second horizon and four workers, reduced median scheduling time from 13.07 s to 9.62 s and end-to-end time from 35.76 s to 31.44 s. Median peak RSS increased from 1,322 MiB to 1,489 MiB. All runs matched on the decision, window/schedule and physics digests, with 597,797 charged path checks.

Each path sample now builds one cache key for its epoch, normalized attitude and mode. The body-limb, Sun and reflected-beam rule entries share this term within the asset partition. Each rule still stores its own result. Across four baseline and four combined runs (including a normal production invocation), the medians were:

| 32 spacecraft × 2,000 sites × 250 s | Before | Both changes |
|---|---:|---:|
| Scheduling | 12.70 s | 9.17 s |
| Opportunity generation | 20.86 s | 20.75 s |
| End to end | 35.16 s | 31.13 s |
| Peak process RSS | 1,339 MiB | 1,191 MiB |

All eight runs matched on the three evidence digests, 493 opportunities, 11 scheduled activities and 13 spacecraft with horizon violations. Discovery accounted for about two thirds of elapsed time after these changes.

### Ten-minute capacity trials at 2,000 distinct sites

The timed driver launches a fresh production VM with four local discovery workers, a one-second J2 and output grid, the two-second opportunity scan, and the reference limb, beam, battery and shared-Sun checks. It measures process wall time including startup, kills the process group at the deadline, and removes the private anchor directory on return. A completed computation reports the physical horizon and resource outcomes separately. From the repository root:

```sh
(cd packages/orbital_mission_reference && MIX_ENV=prod mix compile)
python3 packages/orbital_bench/dev/timed_refined_fleet.py 128 --duration-s 250
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6 --duration-s 1800
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6000 --duration-s 86400
```

The driver sets a 600-second maximum. Path work can consume 100 million callbacks with at most 65,536 cached per-asset rule and service-mode results across the fleet. Each cache miss consumes the work budget, including a repeat after eviction. The final-horizon shared Sun cache has its own 8,192-entry maximum. Standard plans retain the previous one-million path ceiling unless they explicitly configure bounded retention. Attitude and resource replay retain their independent one-million allowances. On the timed path, admission sums estimated grid samples over certified candidate intervals, with a 100-million mission budget and a three-million allowance across in-flight workers. Summary discovery can divide a spacecraft's requests among workers. External evidence sinks continue to receive one ordered batch per spacecraft. Grid samples, opportunity evaluations and path callbacks measure different work.

The original one-million path allowance stopped the 60- and 64-spacecraft cases at 250 seconds of simulated time and the six-spacecraft case at 1,200 seconds. With bounded retention, 128 spacecraft completed the 250-second case in 126.8 seconds of planner benchmark time (1,034 MiB peak process RSS). It used 49,855,700 opportunity evaluations and 3,385,251 path checks, found 1,981 opportunities and scheduled 41 activities. Six spacecraft completed 1,800 seconds in 254.7 seconds (703 MiB), with 26,200,932 opportunity evaluations, 6,252,948 path checks, 397 opportunities and three activities. Both runs reported supported resources. Horizon verification recorded violations on 53 and three spacecraft respectively. These exploratory runs overlapped other work on the M1 host and used a 50,000-evaluation per-pair allowance.

With 512 spacecraft, the 250-second simulation took 452.26 seconds of process wall time and peaked at 3.26 GiB RSS. Discovery took 265.46 seconds and scheduling took 167.49 seconds. The planner charged 199,748,501 opportunity evaluations and 9,957,789 path callbacks, found 8,128 opportunities and scheduled 149 activities. Resource replay reported supported and horizon verification found violations on 207 of the 512 spacecraft. This run used the 50,000 per-pair allowance.

The 640-spacecraft run with the four-slot reader and a 100,000 per-pair allowance finished in 530.62 seconds of wall time with 3.45 GiB peak RSS. The site screen excluded 1,197,212 of 1,280,000 pairs. Discovery took 225.36 seconds and scheduling took 292.37 seconds. There were 249,995,413 opportunity evaluations, 10,950,442 path callbacks, 10,328 opportunities and 171 scheduled activities. Resource replay reported supported. Horizon verification reported 383 supported spacecraft and 257 with violations.

At 768 spacecraft and 250 simulated seconds the driver terminated the process at the ten-minute deadline (600.07 s including termination). The last observed phase was benchmark summary. There was no final report or evidence digest, so this case is excluded from completed capacity measurements.

The six-spacecraft, one-hour simulation reached the ten-minute wall deadline (600.017 s including termination). Other benchmark and test processes ran during part of that trial. It produced no final schedule.

A day at one-second fidelity requires 86,401 anchors per spacecraft. The disk-backed reference path streamed six complete trajectories and indexed the full day. For the first spacecraft, the screen estimated 9,201,276 candidate grid samples across all requests. Request batching admitted that workload into discovery. The first spacecraft/site pair then exceeded the supported 100,000 source-query and function-evaluation allowance. All 6,000 spacecraft would require 518,406,000 anchors at once under the current storage layout. The full target failed admission against the three-million-anchor store budget. The next capacity experiment is to process one spacecraft/time partition at a time: carry the terminal propagation state into the next block, retain the tracking lookback, and join event windows that cross block boundaries before feeding them to scheduling. Compare the partitioned and single-block results on crossing windows, endpoint audits, shared demand, and subsystem replay before timing a full day.

The numerical illumination path shares one row implementation for scalar and batched input. Search materializes detailed checks for retained failures, possible contradictions and endpoints. The 32-spacecraft compact run matched the previous three evidence hashes and 12,442,823 opportunity evaluations. At 512 spacecraft and 2,000 sites, sharing immutable request-to-mode tables reduced the retained validated path policy from 43,847,424 to 366,016 BEAM heap bytes. With 6,000 spacecraft the validated policy occupied 2,580,040 heap bytes. These are shared-term sizes for the policy alone.

A four-slot process-local cache holds up to 256 decoded trajectory states per reader. Slots use the block index and validate the trajectory path on every hit. At 32 spacecraft, two runs with each reader in alternating order gave median discovery times of 16.35 s with one slot and 13.55 s with four. End-to-end medians were 27.20 s and 24.24 s. Median peak process RSS increased from 1.14 GiB to 1.42 GiB. The four runs overlapped a longer horizon trial and matched on all three evidence hashes.

### CPU accelerator check

The shadow-margin microbenchmark uses 301 real trajectory states and Sun vectors from the reference fixture. It repeats inputs for the 4,096-row case. Each backend computes the signed point-Sun cylindrical-shadow margin in f64. EXLA returns the result to host memory for every timed call. At 4,096 rows the warm host-input path took 3,077 µs, resident EXLA input took 132 µs and scalar Elixir took 650 µs. At 32 rows the same paths took 296, 198 and 10 µs. These measurements exclude constructing input columns. The largest observed EXLA difference was below 2 × 10⁻¹² km and all sign classifications matched.

The optimized Rust arithmetic took 4.21 µs for 4,096 rows versus 8.06 µs with loop and SLP vectorization disabled. The M1 build emitted a two-lane f64 square root. Both builds checked every output against the scalar reference. Rust timings exclude packing and the BEAM/native boundary. This experiment measures one margin. A production backend decision still requires a fused illumination kernel, transfer and dispatch costs, and a complete discovery benchmark.

To repeat, pick a scratch directory and replace `/tmp/shadow-rows` below with a path in it:

```sh
(cd packages/orbital_mission_reference && MIX_ENV=prod mix run --no-compile ../orbital_bench/dev/benchmark_shadow_margin.exs export /tmp/shadow-rows)
(cd packages/orbital_propagators_nx && MIX_ENV=prod mix compile && MIX_ENV=prod mix run --no-compile ../orbital_bench/dev/benchmark_shadow_margin.exs compare /tmp/shadow-rows)
rustc --edition=2021 -O -C target-cpu=native packages/orbital_bench/dev/benchmark_shadow_margin.rs -o /tmp/shadow-simd
rustc --edition=2021 -O -C target-cpu=native -C no-vectorize-loops -C no-vectorize-slp packages/orbital_bench/dev/benchmark_shadow_margin.rs -o /tmp/shadow-scalar
/tmp/shadow-simd /tmp/shadow-rows.4096
/tmp/shadow-scalar /tmp/shadow-rows.4096
```

### Anchor spacing versus RK4 step over a full day

At 30-second spacing, retaining every thirtieth state from a one-second RK4
integration reduced the anchor count from 86,401 to 2,881 for one spacecraft.
The largest position discrepancy with Orekit over 24 hours was 1.98 mm.
Increasing the RK4 step to 30 seconds at that same spacing produced a 63.2 m
discrepancy. Using the same value for both controls changes the accuracy tradeoff.

| Stored anchor spacing | Maximum RK4 step between stored anchors | Anchors per day, including endpoints | Maximum position error (m) | Maximum velocity error (m/s) |
|---:|---:|---:|---:|---:|
| 1 s | 1 s | 86,401 | 0.0000192 | 0.0000000205 |
| 10 s | 1 s | 8,641 | 0.0000192 | 0.0000000269 |
| 10 s | 10 s | 8,641 | 0.399 | 0.000432 |
| 30 s | 1 s | 2,881 | 0.00198 | 0.00000191 |
| 30 s | 30 s | 2,881 | 63.2 | 0.0684 |
| 60 s | 1 s | 1,441 | 0.0664 | 0.0000632 |
| 60 s | 60 s | 1,441 | 1,751 | 1.90 |

Each error is the largest sampled Euclidean state-vector difference over 5,761
queries. The query grid includes every minute boundary, plus offsets of 9.5,
29.5 and 59.5 seconds inside each minute. Each trial used the production disk
anchor writer and J2 sampler. Between anchors the sampler takes one local RK4
step over the elapsed fraction of the anchor interval, even when a smaller RK4
step was used to produce the anchors. Keeping a one-second integration step
gave the same stored-anchor error at the minute boundaries for all four
spacings. The larger discrepancies in the 30 s/1 s and 60 s/1 s rows came from
queries between anchors.

The comparison uses the 600 km circular reference orbit, its specified J2 and
central gravity, and the hash-verified Orekit 13.1.7 adaptive Dormand–Prince
generator. Java initializes from orbital elements independently of the
production trajectory. The generator evaluates inertial position and velocity
at matching elapsed times. Constant Earth-angle and Sun inputs fill its required
geometry columns for the day extension. Those columns have no role in the
inertial comparison. Window boundaries, slew feasibility and schedule digests
require separate comparisons. The measured errors apply to this orbit and epoch
grid.

From the repository root, run the offline 6,000 s comparison first, then the
24-hour comparison with Docker and network access to the pinned dependencies:

```sh
(cd packages/orbital_mission_reference && MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_anchor_accuracy.exs)
(cd packages/orbital_mission_reference && MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_anchor_accuracy.exs --day)
```

The offline comparison uses the 301 checked-in Orekit epochs. With equal
spacing and integration step, the maximum position differences at 1, 10, 30
and 60 seconds were respectively 0.00000158, 0.0150, 1.34 and 25.0 m.
The full-day generator uses the same pinned Java source and integration
tolerances on the extended epoch grid. Its output CSV SHA-256 was
`a63a02a990d3f34aef91285ed1e7333a7b5d4848e1e22e760dcead0cc4c6a759`.

## Decision record — CPU and GPU discovery backends

Use the fused Rust kernel for CPU illumination work when the caller enables the
native backend. Keep the scalar Elixir evaluator as the reference for numerical
parity, boundary refinement and evidence. Reserve EXLA for a GPU implementation
that keeps state, site and margin arrays on the device across multiple stages.
A resident GPU pipeline still needs an end-to-end benchmark on GPU hardware.

The Rust kernel accepts up to 4,096 packed rows on a dirty CPU scheduler. Each
row contains the inertial position, unit Sun direction and Earth rotation. Site
and optical constants can be broadcast or vary by row. The outputs include
shadow distance in km, elevation clearance in degrees, nominal irradiance,
specular and incidence geometry, and the quantities used to build the original
evidence. The coarse screen uses separate conservative bounds around intervals.
A native row by itself describes one instant.

Build the optional library and run a comparison from the repository root:

```sh
packages/orbital_reflector/native/illumination/build
(cd packages/orbital_mission_reference && MIX_ENV=prod mix compile)
python3 packages/orbital_bench/dev/timed_refined_fleet.py 640 --duration-s 250 --demand-seconds 40
python3 packages/orbital_bench/dev/timed_refined_fleet.py 640 --duration-s 250 --demand-seconds 40 \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination
```

The optional `--combine-workers` switch groups immediately available jobs from
multiple workers into one NIF call. A six-spacecraft, 2,000-site, 250-second run
combined 135 batches and used 1,772 native calls. All three evidence digests,
97 opportunities and 2,259,019 charged evaluations matched the scalar run.
The original one-margin microbenchmark excluded packing and dispatch. On the
same six-spacecraft workload, separate runs measured 4.13 s discovery in Elixir
and 5.01 s with direct Rust calls. These observations support keeping backend
selection explicit. Obtaining the microbenchmark speedup in mission discovery
requires removing additional per-sample work in the event and evidence path.

The [numerical batch interface](numerical_batch_interface.md) specifies the indexed layout and evidence contract.

## Shared demand and daily search controls

The fixed-window scheduler credits delivered service up to each site's demand.
Several spacecraft may serve one site. At most twelve windows are solved
jointly, including cross-spacecraft contention. Larger problems use per-asset
routes against a shared ledger. Workers propose routes concurrently, and the
coordinator replans stale proposals in deterministic spacecraft order. Routes
over 128 windows or with more than eight repeatedly visited demand-limited
sites retain four alternatives at each eligible frontier. The same bounded sweep
applies if an exact window would require over 256 distinct demand histories. The physical evaluator
checks the proposed service slots and the final ledger credits accepted bookings.
The earliest service slot in each discovered window is the candidate. Rejected
physical slots can leave demand unmet.

On the 40-second demand profile at 2,000 sites over 250 seconds, measured
scheduling times including replay were 1.35 s (32 spacecraft), 17.85 s (512)
and 23.26 s (640), or 42, 35 and 36 ms per spacecraft. The fixture scheduled
10, 97 and 98 activities respectively. These measurements cover this demand
distribution and horizon.

With sparse summary discovery, `--time-blocks` writes trajectory anchors in
64-anchor blocks. When dense blocks exceed the three-million-anchor store
budget, it persists one seed per block and reconstructs intermediate anchors
on demand. Each reader caches at most 4 dense blocks or 64 reconstructed blocks.
Long event searches retain the original epoch grid and tracking lookback and
release per-scan evidence across certified gaps. The event evaluation limit
applies to each connected search block. Reported evaluation counts sum all
blocks. Output-grid and sparse admission limits apply independently.

`--anchor-step-s 30` sets storage spacing independently of integration resolution.
`--coarse-scan-s 15` through `30` enables outward-rounded visibility,
Sun, incidence, footprint and irradiance bounds. Discarded intervals cannot
satisfy the numerical model. Inconclusive intervals retain the original fine
event search, including its finite-cadence limits. A coarse block cannot be
shorter than the stored anchor interval.

### Full-day reference run

The 6-spacecraft, 2,000-site, 86,400-second run completed in 580.46 s wall
time under the 600 s driver deadline. Discovery took 551.74 s and found
15,548 windows. Scheduling and replay took 18.04 s. The run used 30 s anchor
spacing, 1 s integration, 30 s coarse enclosures and 2 s confirmation.
Discovery charged 263,933,223 evaluations across connected search blocks and
made 179,266 native batches. The admission cap of 100 million applies to
indexed grid samples, while the event counter includes multiple functions per
sample and refinement queries. All six final horizon assessments and the
resource assessment were unknown. The scheduler credited zero service.

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6 --duration-s 86400 \
  --sites 2000 --demand-seconds 40 --time-blocks --anchor-step-s 30 --coarse-scan-s 30 \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination
```

The full-day measurement includes competing local development work. It predates
the tighter centered enclosures and named-metric allocation changes. A separate
one-hour, 6-spacecraft, 32-site check gave the same 14 opportunities, 179,836
evaluations and all three digests with and without block splitting. On the
16-site full-day diagnostic, 22 proposed bookings produced 15 unknown path
checks, six path violations and one infeasible incoming transition. This
diagnostic identifies physical checks that prevented delivery on that fixture.

### Discovery timing and parity at 640 spacecraft

A sequential comparison used 2,000 sites, a 250 s horizon, four discovery
workers and 40 s demand per site. All three configurations found 10,328
opportunities, produced 98 activities and credited a weighted score of 58,800.
The two fine runs matched all three digests. Coarse screening matched the
window/schedule and physical digests. Its per-request diagnostic digest changed
because certified exclusions omit individual rejection diagnostics.

| Scan and backend | Discovery (s) | End to end (s) | Peak child RSS (MiB) | Charged event evaluations |
|---|---:|---:|---:|---:|
| 2 s fine, Elixir | 179.41 | 206.61 | 1,792 | 249,995,413 |
| 2 s fine, direct Rust | 185.06 | 212.31 | 1,850 | 249,995,413 |
| 16 s certified, direct Rust | 47.84 | 77.03 | 2,143 | 31,684,178 |

The fine Rust run dispatched 212,310 native calls. It missed the tenfold
discovery target. The certified run reduced event evaluations by 7.89× and
Rust discovery time by 3.87×. The peak RSS includes scheduling, evidence and
hashing. These measurements preceded moving shared payload exclusions into
admission and indexing event callback identities by constraint ID.

A separate profiled 32-spacecraft run using the certified scan recorded 718
discovery-worker stack samples. Event cache and accounting accounted for
27.9%, illumination geometry and model operations for 26.3%, event search for
24.7%, and evidence validation for 12.8%. The profile includes Elixir model
projections and scalar refinement. The percentages describe sampled worker stacks across the discovery phase.

On the later full-day repeat, tighter enclosures, upstream pair pruning and
event-cache changes brought wall time to **287.57 s**, including 265.75 s
discovery and 15.91 s scheduling. Peak child RSS was 1,316 MiB. The run
excluded 4,761 asset–site pairs in the index and charged 210,490,887 event
evaluations. Both full-day runs found the same 15,548 opportunities and
matched the window/schedule and decision digests. The later run used the
original physical-proof mesh and produced a different physical evidence
digest. All six horizon assessments and resource status remained unknown.
Of 2,588 proposed service slots, 1,788 had unknown path checks, 768 violated
a path constraint, 28 failed an incoming or outgoing transition and four
exceeded tracking acceleration limits. No delivered service was credited.

### Final comparison with shared payload screening and indexed callback lookup

Fresh sequential VMs repeated the same 640-spacecraft, 2,000-site, 250-second
workload. The fine Elixir and Rust runs again matched all three digests and
their charged evaluation totals. The certified run matched all 10,328 windows,
98 bookings, weighted service score and the physical evidence digest.

| Backend and scan | Discovery (s) | End to end (s) | Peak child RSS (MiB) |
|---|---:|---:|---:|
| Elixir, 2 s fine | 178.14 | 206.28 | 1,831 |
| Rust, 2 s fine | 182.31 | 210.19 | 1,887 |
| Rust, 16 s certified with 2 s confirmation | 46.53 | 77.39 | 2,378 |

The certified scan reduced discovery time by **3.92×** relative to fine Rust
and excluded 1,266,414 of 1,280,000 pairs in the index. Peak child RSS was
491 MiB higher. The 5× discovery and 10× native-backend targets remain open.
With the certified scan, scheduling including physical evaluation and replay
took 1.36 s at 32 spacecraft, 16.71 s at 512 and 18.90 s at 640. The
corresponding per-spacecraft costs were 42.4, 32.6 and 29.5 ms. These were
local-worker runs.

### Full-day indexed discovery across BEAM nodes

The reference planner accepts connected BEAM node names in `discovery_nodes`
for compact, indexed summary discovery. For example, with the same release and
model modules loaded on each node, the following distributes up to four
concurrent batches over the coordinator and the connected workers. Load the
illumination NIF on each worker when measuring the native backend.

```elixir
Orbital.MissionReference.Attitude.Reference.run!(mission, study,
  include_samples: false, refined_screen: true, discovery_sink: :summary,
  discovery_nodes: [node() | Node.list()], discovery_workers: 4,
  anchor_step_s: 30, coarse_scan_s: 30, time_blocks: true,
  sparse_grid_budget: 100_000_000
)
```

The coordinator propagates independent spacecraft concurrently, then sends
selected anchors and their screening bounds with each remote job. Workers can
reconstruct states without access to the coordinator's temporary directory.
Request batches merge in input order before shared-demand scheduling and
physical verification on the coordinator. In a 250-second test with six spacecraft, 25 sites
and two local BEAM VMs, the remote VM evaluated illumination and the entire
report matched the local result. Network throughput across hosts is unmeasured.

With an explicit indexed grid budget, time-block summary discovery counts
the endpoint states it actually retains. A fleet exceeding three million
logical output states builds its visibility and illumination bounds on demand
for each spacecraft. Durable checkpoints, in-flight grid work, total admitted
grid work and event-search budgets still have independent limits. On a
32-spacecraft propagation-only test over a day, serial checkpoint preparation
took 5.37 seconds and four workers took 1.75 seconds. The ordered endpoints
matched exactly at one-second RK4 fidelity and 30-second anchor spacing.

Indexed admission uses the same certified intervals as compact illumination
discovery, including the allowance for touching grid cells. On the first
spacecraft of the full-day fixture, 1,111 site requests survived the screen.
Charging the horizon spans alone gave 4,970,266 grid samples. Charging the
illumination spans gave 1,134,957. These counts measure admission work units.
Event evaluation and physical verification use separate counters.

Remote result batches also omit repeated copies of the shared environment.
For 25 reference illumination sessions, the uncompressed Erlang external term
size fell from 225,587 to 12,737 bytes, and restoring the coordinator's scene
reproduced every session exactly.

A paired two-hour run at six spacecraft and 2,000 sites kept the same dataset
path, fleet, one-second RK4, 30-second anchors, and two-second confirmation
grid. Splitting each 30-second certificate into four conservative enclosures
reduced event evaluations from 17,503,196 to 13,858,673. Discovery took 36.34
and 31.32 seconds respectively, while peak child RSS rose from 730 to 781 MiB.
Both runs found 1,362 windows and matched the window/schedule, decisions and
physical evidence digests. The timings overlapped a separate fleet preparation
run, so the work counts are the more reproducible comparison.

At **6,000 spacecraft × 2,000 sites × 24 hours** the former one-second output
grid check rejected 518,406,000 logical states before propagation. The streamed
run with deferred bounds prepared all 6,000 checkpoint files (99,288,000 bytes
of payload on disk), and the ten-minute watchdog stopped it in indexed grid
admission. Wall time including shutdown was 600.01 seconds and peak child RSS
was 460 MiB. There was no discovery or schedule result. Other benchmarks and
validation shared the machine during part of this run.

On the earlier 12-spacecraft full-day baseline, 31,069 opportunities reached
the scheduler. The run took 466.18 seconds, including 432.57 seconds in
discovery, and peaked at 1,860 MiB. It proposed 2,720 bookings. Path
feasibility was unknown for 1,881 and the start-grid checks rejected the
other 839. Verified service was zero. A repeat with tighter sparse-anchor
certificates that ran concurrently with fleet preparation timed out during
discovery. It produced no digest or end-to-end speedup measurement.

A separate 16-spacecraft full-day run at all 2,000 sites completed in **484.04
seconds** and peaked at **2,547 MiB**. Discovery took 440.67 seconds and
scheduling took 23.33 seconds. The planner found 41,457 opportunities over
444,292,381 charged event evaluations. Of 2,743 proposed bookings, 1,898 had
unknown path feasibility and 845 failed placement checks. All verified service
totals were zero. This run used four local workers and did not overlap the
6,000-spacecraft benchmark.

The subsequent 20-spacecraft run used the same controls on its own. It
entered discovery 15.63 seconds after preparation began and remained there
when the watchdog stopped the VM at 600.02 seconds. Peak child RSS was
1,372 MiB through termination. In this sweep, 16 spacecraft completed under the
deadline. Fleet sizes 17 through 19 were not timed.

## Distributed admission and the cost of scanning window interiors

The single-machine reference target uses an eight-core Apple M1 with 16 GiB
of RAM, four discovery workers, and a 600-second end-to-end deadline. The
full workload requires ten spacecraft-days per wall second. Physical cluster
size and throughput remain to be measured.

With sparse summary output, each discovery worker builds the visibility
bounds for its assigned spacecraft, selects sites, estimates the fine-grid
charge, and searches its admitted work. The coordinator reconciles charges
in input order. A numeric mission allowance retains its cumulative meaning.
For independent allowances pass `--spacecraft-grid-budget N` to the timed
benchmark. Both modes bound outstanding work across the current workers.
External output callbacks still complete mission admission before delivery.

In the 6,000-spacecraft run, initial trajectory and checkpoint preparation
took 257 seconds. The combined admission and discovery stage began at 258.27
seconds. The watchdog ended the run there at 600.02 seconds, with peak child
RSS of 711.6 MiB. This run predates the shared site-darkness index and the
scheduler change below. Some validation ran concurrently. There is no window
count, schedule, or full-run peak memory measurement for this workload.

With the site index and scheduler changes, 20 spacecraft entered discovery at
10.73 seconds and timed out there at 600.05 seconds with 902 MiB peak child
RSS. The run used a three-million grid allowance per spacecraft and overlapped
validation. Its RSS covers work through termination. At that point the largest measured
full-day completion on this hardware was 16 spacecraft.

The timed benchmark accepts `--coordinator-name "$COORDINATOR"` and repeatable
`--discovery-node "$WORKER"` arguments. Start compatible named BEAM nodes
with matching application code and distribution cookies, and load the
illumination NIF on each worker when selecting native evaluation. The
discovery worker count controls total concurrent jobs. RSS and batch counters
cover the coordinator VM on distributed runs. A two-VM loopback check traced
indexed admission on the remote worker and compared the entire report with
local execution. A remote-only CLI run also matched the local run's window,
decision, and physics digests. On remote workers the bounds builder and
the state sampler share a checkpoint identity, so both can reuse reconstructed
anchor blocks within the same worker process.

A remote-only loopback check with the typed budget compared the complete six-spacecraft
short-horizon report against local execution. Both used six batches, 13,554 candidate
samples, 62,462 replay calls, 527,172 spool bytes, 506,073 retained bytes and
16,651,984 final-report bytes.

### Which geometric work survives the screen?

The benchmark sums the durations of the intervals submitted to the fine grid
for each pair and the durations of all returned opportunities before scheduling.
It counts overlapping service at different sites or from different spacecraft
once per pair. This measures pair-time coverage. Root refinement, endpoint
verification, and the cost of an individual evaluation need separate timing.

For six spacecraft, 2,000 sites, and two hours, the fine grid covered
569,100 pair-seconds and 1,362 opportunities covered 513,400.31 pair-seconds.
The ratio was **1.11**. Repeating the run with shared site-darkness intervals
and the scheduler changes preserved both durations and all three digests.
The six-spacecraft full-day run measured 6,828,942 fine-scanned pair-seconds
and 6,170,461.03 window pair-seconds, also **1.11**. It completed in 211.49 seconds
with 1,474.5 MiB peak child RSS. Discovery took 186.98 seconds, scheduling
took 17.64 seconds, and 15,548 windows yielded 2,588 proposals and zero
verified bookings. Planning status was unknown.

The planner now intersects candidate spans with conservative site-night
intervals reused across spacecraft. The coarse spacecraft shadow test already
runs once per spacecraft block. At the scheduler, independent sets of sites
can be booked concurrently. Spacecraft sharing a site retain their order even
at disjoint times because they can still consume the same daily demand.

At this density, skipping certified interiors is a better candidate for a
large discovery gain than further rejection of empty space. A positive
certificate must cover every active margin, including tracking and shadow,
and return uncertain intervals to the existing fine search. The ground normal rotates over each interval, so an inertial cubic Hermite
trajectory still has a time-dependent projection onto that normal. Root refinement also needs a
bracket or a separate treatment of tangencies and multiple roots.

### Interpolation and shell reuse

The full-day Orekit comparison used 10,081 query epochs. With a one-second
RK4 integration step, the maximum sampled off-anchor errors for cubic Hermite
position and velocity are given below.

| Anchor spacing | Position error | Velocity error |
| ---: | ---: | ---: |
| 10 s | 0.000256 m | 0.0000349 m/s |
| 30 s | 0.02065 m | 0.00175 m/s |
| 60 s | 0.33039 m | 0.01652 m/s |

These results characterize one reference orbit. The planner continues to use
the RK4 sampler for which its current exclusion certificates were derived.
The archived one-hour J2 propagation benchmark offers a separate comparison
for batching. At 1,000 spacecraft, ten-second integration steps and
60-second output, three warm EXLA CPU runs took 101–112 ms, compared with
165–179 ms for the eight-worker scenario runner. That experiment excludes
full-day checkpoint production and discovery.

The shell experiment sampled four fixture members every 60 seconds for a
day. A pure 15-degree RAAN rotation had a maximum sampled residual of
0.027 mm. For a one-degree phase offset the nominal 16.115-second shift
started 1.44 m away and reached 1,432 m of residual. Using phase reuse to
exclude pairs would require a conservative deviation bound throughout each
interval. Reproduce the two experiments from the reference package with
`mix run ../orbital_bench/dev/benchmark_anchor_accuracy.exs --day` and
`mix run ../orbital_bench/dev/benchmark_shell_symmetry.exs`.

## Native interval classifier in shadow mode

Use the timed benchmark with the release illumination NIF and
`--interval-shadow` to compare interval decisions with the completed
planner report. Run the full-day reference fixture from the repository root.

```sh
packages/orbital_reflector/native/illumination/build
(cd packages/orbital_mission_reference && MIX_ENV=prod mix compile)
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6 \
  --sites 2000 --duration-s 86400 --anchor-step-s 30 --coarse-scan-s 30 \
  --workers 4 --time-blocks --spacecraft-grid-budget 3000000 --demand-seconds 40 \
  --interval-shadow \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination
```

The shadow pass uses the same RK4 anchors and rotating Earth and Sun
environment as discovery. Each native call handles one anchor segment and the
sites selected by the horizon index. The kernel bounds range by projecting
the site onto the linear trajectory segment and expanding for curvature,
the independently propagated endpoint and site rotation. It bounds the
elevation numerator separately so along-track motion is retained. The
remaining bounds cover daylight, cylindrical shadow, mirror incidence and
the specular bisector, both beam size checks, irradiance and tracking.

A feasible classification requires every check to pass throughout the
interval. Proving tracking also requires the previous mirror normal. When
the lookback crosses an anchor join, the bound includes the preceding
segment's curvature error, its position mismatch at the join, and the
velocity difference multiplied by the lookback. Unresolved 30-second
intervals split down to 1.875 seconds. The classifier returns ordered
runs and a limiting constraint. Scheduling, endpoint evidence, root
brackets and all reported opportunities still come from the reference search.

| Six spacecraft, 2,000 sites, 24 h | Pair-seconds |
| --- | ---: |
| Window time in the reference report | 6,170,461.03 |
| Window time inside fully feasible runs | 5,893,000 |
| Window time in unresolved runs, including tracking lookback | 277,461 |
| Reference window time inside exclusions or outside the index | 0 |

On this fixture, 30-second classifications alone covered 80.2% of reference
window time. Subdivision and tighter range bounds increased coverage to
92.7%. Covering the tracking lookback across joins raised it to 95.5%.
The final classifier left 574,552 indexed pair-seconds unresolved, including
both feasible and infeasible time. Elevation was the first unresolved margin
for 366,917 pair-seconds. These counts precede any grid padding or window
edge confirmation.

For six spacecraft and 25 sites over two hours, the benchmark verified
certified and excluded spans at both ends and at one-second spacing, recording
53,710 scalar checks with zero disagreements. The full-day audit compared
every returned interval with the 15,548 reference windows. It also checked
excluded and feasible run midpoints with the independent scalar model and used one-second
checks throughout feasible runs extending outside returned windows. All
1,860,799 scalar checks agreed. Rust fixtures exercise two crossings inside a
single block, a grazing threshold, displaced stored endpoints, and the
tracking lookback. The shadow pass supplies no end-to-end speedup measurement
because the planner still executes the complete fine search.

The final combined run finished in 273.35 seconds at 1,512 MiB peak child
RSS. The production discovery stage took 176.66 seconds. The additional
shadow pass took 74.20 seconds including trajectory preparation, scalar audits
and report comparison. Of that time, 2.25 seconds covered site index queries,
packing, native classification and unpacking. Earlier validation overlapped
part of the benchmark. The remaining performance test is end-to-end discovery
with fine evaluation restricted to unresolved regions while preserving
endpoint verification, unknown intervals and conservative boundary placement.


## Production discovery with certified interiors

The reference planner enables certified interiors by default for indexed
summary discovery with an integer coarse scan, native illumination and an
integer tracking lookback of at least one second. Use
`certified_interiors: false` or `--no-certified-interiors` with the refined
fleet benchmark to scan the full candidate grid. Omit `--interval-shadow`
when timing production skipping. On the six-spacecraft clustered fixture,
the 54 window identities and boundaries stayed fixed. Fine scan fell from
7,920 to 582 pair-seconds and evaluation charges from 192,489 to 25,077.
The first window's sample count fell from 151 to 15. Scheduling and
remaining resource budgets matched after excluding sample counts.

The classifier bounds the displacement of the rotating site by its actual
geocentric distance times the angular displacement. Range and elevation use
the same site position. The body radius in the spacecraft shadow and J2
checks stays fixed. Sites at different heights can share darkness intervals
because the model projects the distant Sun onto the same geodetic normal.

The planner computes source-bound certificates on the original J2 anchors
and matches each certificate to its prepared optics, site and tracking
lookback. Within each certified span it retains the first and last fine-grid
epochs and checks the resulting cell's midpoint. Uncertain cells, bracket
refinement, eligibility margins, endpoints and post-schedule verification
use the existing evaluator. Separate candidate runs keep their gaps. The
sample count records evaluations actually made, so reports from the two
modes can legitimately differ in that field. The comparison digest omits
only those window sample counts when comparing the plan.

Six spacecraft, 2,000 sites and 24 hours on the eight-core Apple M1 with
four local discovery workers produced the following back-to-back measurements.
Each run started a fresh production VM after compilation and validation
finished. The enabled run went first. Both used one-second J2 integration,
30-second anchors and coarse blocks, a two-second fine cadence, and the
same site demand and budgets.

| Measure | Baseline | Certified interiors |
| --- | ---: | ---: |
| Preparation | 2.97 s | 4.85 s |
| Discovery | 171.82 s | 32.35 s |
| Preparation and discovery | 174.79 s | 37.20 s |
| Scheduling | 15.85 s | 16.17 s |
| Whole benchmark wall time | 194.92 s | 57.68 s |
| Peak child RSS | 1,705 MiB | 1,566 MiB |
| Fine-scanned pair-seconds | 6,828,942 | 989,038 |
| Charged opportunity evaluations | 166,268,124 | 28,019,578 |

Discovery was 5.31× faster. Including preparation, where this fixture builds
the certificates, the speedup was 4.70×. End-to-end wall time improved 3.38×.
All 15,548 window identities and boundary times matched exactly, as did
the physical verification digest and the entire plan after omitting window
sample counts. Both runs proposed 2,588 bookings and credited zero verified
service. Peak RSS varied between runs, so this pair alone cannot establish
a general memory reduction.

## Measured resource envelopes

The certified-interiors comparison used six spacecraft, 2,000 distinct sites, one request per
site, 40 s of demand per site, a continuous day, 30 s anchors, the native interval and point
kernels, and four workers. Each observation started a fresh VM on the eight-core Apple M1
with 16 GiB RAM, macOS 15.8, OTP 29 and Elixir 1.20.4. All five window, schedule, decision
and physics digests matched across all six runs. Each run returned 15,612 windows.
Wall time includes fixture generation and report hashing. Legacy and budgeted values are
paired by run number below. Baselines ran first.

| Run | Legacy discovery (s) | Budgeted discovery (s) | Legacy wall (s) | Budgeted wall (s) | Legacy peak RSS (MiB) | Budgeted peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 32.01 | 28.10 | 58.34 | 51.94 | 1,406.5 | 1,467.1 |
| 2 | 35.30 | 29.20 | 60.80 | 53.29 | 1,398.8 | 1,539.2 |
| 3 | 29.19 | 30.33 | 52.60 | 54.67 | 1,410.5 | 1,427.5 |
| Median | 32.01 | 29.20 | 58.34 | 53.29 | 1,406.5 | 1,467.1 |

The typed path charged 6,992,061 candidate samples and 334,324 replay callbacks in each
run. Median worker time spent estimating the candidate grid was 856 ms, or 0.73% of four
workers' available discovery time. Median worker time sizing result payloads and retained
opportunities/sessions totaled 130 ms, or 0.11% of capacity. These counters measure the
named accounting operations and exclude worker startup, planning the request index and
coordinator dispatch. Final report sizing took 92–96 ms outside discovery. The overlapping
wall-time ranges limit the precision of a throughput comparison.

To reproduce the measurements, save the fields of the admission example above as JSON,
then run from the repository root with the compiled production dependencies and release NIF:

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 6 \
  --admission budget.json --workers 4 --sites 2000 --duration-s 86400 \
  --anchor-step-s 30 --coarse-scan-s 30 --time-blocks --demand-seconds 40 \
  --rss-limit-mib 8192 --timeout-s 600 --certified-interiors \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination
```

### Credit depth and worker occupancy

Reducing the per-batch grid ceiling to 450,000 produced 18 batches for six spacecraft.
Two fresh-VM repetitions alternated each depth at identical science settings. Occupancy
is summed time spent preparing and executing spacecraft work divided by discovery wall
time and the four available slots. It includes time spent inside model callbacks.
All five digests and the 6,992,061 grid-sample charge matched the one-batch runs.

| Batches per spacecraft | Credit depth | Discovery (s) | Occupancy | Wall (s) | Peak RSS (MiB) |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1 | 28.10, 29.20, 30.33 | 75.7%, 76.1%, 73.4% | 51.94, 53.29, 54.67 | 1,467, 1,539, 1,428 |
| 1 | 2 | 32.52 | 77.8% | 57.71 | 1,472 |
| 3 | 1 | 55.53, 53.42 | 41.3%, 39.2% | 81.39, 78.07 | 1,302, 1,513 |
| 3 | 2 | 33.18, 33.31 | 71.0%, 72.2% | 58.40, 57.89 | 1,539, 1,544 |
| 3 | 2 shared | 31.35, 31.85 | 77.7%, 77.7% | 56.70, 56.02 | 1,429, 1,634 |

The first four rows used a fixed depth per worker. The final row used the shared pool. With one batch per spacecraft both
depths issue exactly one grant per asset, so depth cannot explain their timing difference.
With several batches, the shared pool can reassign spare grants from a short job to a
longer one. Its default depth of two permits eight outstanding results at four workers.
Setting the depth to one halves that allowance. In manifest order, a slow first asset can
still hold up emission once later assets occupy the spare grants.

In the fixed-depth measurements a second grant let later spacecraft continue searching while an earlier result was
being consumed in input order. Median discovery time fell by 39% with the smaller
batches. Even with two credits the 18-batch search took longer than the six-batch
run. The capacity denominator includes idle time and the busy-time numerator includes repeated
batch setup. The individual cost of resetting the per-batch environment cache remains unmeasured.

The legacy summary used a three-million-sample spacecraft budget and split each
asset into many small batches. The restricted version let later workers start one batch
and then wait for earlier spacecraft. Granting all admitted legacy batches restored the
original concurrency. All five science digests matched in every run.

| Legacy dispatch | Discovery (s) | Wall (s) | Peak RSS (MiB) |
| --- | ---: | ---: | ---: |
| Main | 32.01, 35.30, 29.19 | 58.34, 60.80, 52.60 | 1,406, 1,399, 1,410 |
| One grant per worker | 74.89 | 98.33 | 1,588 |
| All admitted legacy batches | 27.37, 31.31, 30.83 | 52.14, 55.42, 55.22 | 1,348, 1,552, 1,427 |

### Why the six-spacecraft day credits zero service

A repeat of the certified-interiors six-spacecraft day with 2,000 sites, 40 seconds
of demand per site and four workers found 15,612 windows. The shared-demand planner
proposed 2,582 bookings. Each rejected booking left the spacecraft at its initial
state for the next placement attempt. The benchmark's `first_path_failures` field
counts the first failing scope and the distinct reasons seen across the tested meshes.

| First failing path scope | Unknown | Violated |
| --- | ---: | ---: |
| Incoming transition, including the hold from the initial epoch | 1,750 | 767 |
| Terminal transition and hold | 32 | 0 |

All 1,782 unknown outcomes exhausted the per-segment sample budget. Of the 767
violations, 765 had a limb-axis witness, one a Sun-axis witness, and one a reflected-beam
witness. Another 12 bookings failed the incoming kinematic transition, 14 failed the
outgoing transition, five exceeded tracking acceleration, and two exceeded tracking
rate. All 2,582 proposals thus failed before service could be credited. Each spacecraft
starts with one non-replenishing observation token and each booking costs one
token. Even if every physical check passed, the six spacecraft could book at
most six activities and deliver 120 seconds. Discovery took
31.84 s and scheduling took 15.93 s, including 2.26 s of final resource replay in
this run. The earlier 2,588-proposal observation used a different discovery baseline.

### Bounded shared-demand scheduling

Use the typed admission envelope with summary discovery and compact replay. The
`shared_demand` option takes `%{mode: :bounded, sites: sites, site_change_s: gap}`.
Each site entry declares `%{"priority" => weight, "demand_s" => seconds}`.
The result format is `verified_fleet_summary.v1`. Its activities have passed
endpoint, attitude, path, and enabled resource checks. Each site's delivered
seconds include simultaneous service from different spacecraft. Credited
seconds are capped at demand. The objective sums priority times credited
seconds. Unmet seconds and a separate idle verdict are available even when
there are no bookings.

The coordinator dispatches a complete asset whenever a worker slot opens.
Each dispatch snapshots the current ledger for the sites that asset reads.
Assets awaiting commit, running assets and the asset under assembly share a
window of at most `workers * prefetch_batches` assets. The retained-byte limit
can apply backpressure sooner. The report records both peaks and the largest
individual asset payload.
The coordinator debits demand in input order and rechecks stale snapshots.
[Parallel audits](#parallel-audits-for-bounded-verified-routes) overlap
with later proposals. A lost scheduling worker can retry locally. All replay
callbacks count against the mission budget.
Distributed workers reserve up to 1,024 callback credits of one kind at a time.
The final grant can be partial. A worker returns unused credits at completion.
The coordinator recalls unused credits before rejecting a charge, and forfeits
the outstanding reservation when a worker disappears.

For each available window, the selector considers at most three starts on the
declared grid. It reports how many starts it omitted. Its dynamic program keeps
eight labels per frontier, checks the static resource budget and screens the
initial, neighbor and terminal arcs with the declared slew timing. Stable
opportunity IDs and start times break score ties. The **relaxed proposal** is
the best route found by this bounded search. It can fall below the optimum.

Each worker verifies a singleton, then attempts insertions into the verified
route. It tries slots from the relaxed proposal first. Within a candidate group
it prefers marginal weighted credit, then the smallest increase in route span,
then the stable identifier and start. A rejected insertion preserves the
previous verified timeline. `max_repairs` defaults to eight rejected trials
per asset and accepts 1–1,024. Successful insertions do not spend this allowance.
An optional positive `max_trials` caps accepted and rejected trials together.
The report records whether the asset exhausted candidates, its static budget,
its repair allowance or its total trial allowance. For each unresolved
opportunity/start pair it records the first failing check from its last
rejection, including checks on a neighboring activity. At either search bound
it also counts distinct screened starts never tried, including starts that have
since become ineligible on the incumbent. Each successful insertion receives a full-cadence check after
the coarse screen.

Compact path proofs are scoped to one prepared asset and distinguish the
declared mesh, mode, motion and interval-proof inputs. A resource model can
opt in to deterministic replay with `replay_deterministic?/1` for its prepared
session. A prefix checkpoint stores complete model state, first witness,
extrema, margins and coverage on each declared grid. Other models replay from
the initial state. Battery state includes cumulative curtailed and unserved
energy. Reaching capacity alone cannot establish equal state. The implementation
resumes at matching prefix boundaries and integrates the remaining intervals.
`force_recompute: true` disables cross-trial proof and checkpoint reuse for an
independent run of the same numerical code.

#### Reference assumptions and search quality

The historical inherited-budget workload retained one observation token per spacecraft.
The separate day-service workload supplied 48 as an assumed daily operations allowance.
In both, the panel faces the sunward orbit normal at the initial epoch. The
terminal mode assumes the mirror is stowed throughout return to standby.
Between services the transition mode continues to reflect. In the original eight-total-trial six-spacecraft run, 32 distinct
extensions were rejected. The first failure in 19 was the initial slew cruise,
in 12 it was the between-service hold, and in one it was terminal acceleration.
Of the 19 initial cruises, 18 violated the fixture's `limb_axis` rule and one
violated `sun_axis`. The 12 holds and the terminal acceleration also violated
`limb_axis`. The initial direct eigen-axis slew through this keep-out geometry
was the most frequent first failure under the original trial cap. The
between-service hold was the next most frequent.
A shared arc can produce both an outgoing and an incoming witness on neighboring
bookings. Counting both gives 28 hold witnesses on just 16 rejected timelines.
The spacecraft completed 4, 1, 1, 1, 8 and 1 bookings. The day case retains the
direct transition and hold.

On 18 generated contested cases with two to four assets and up to 12 windows,
exhaustive subsets and the existing joint planner both scored 422 in aggregate.
The bounded per-asset selector scored 410 and the greedy scheduler 216 at the
same service caps. These fixed-window cases isolate the selection heuristic.
On a full-day repair experiment, worker time was 882.75 s for verification
and 1.25 s for route selection. Ledger commits took 2.17 ms in total.
Selection and ledger updates remain in Elixir.

Under the original eight-total-trial cap, the six-spacecraft, 2,000-site, 48-token reference committed 16 bookings
on the day mesh and credited 320 seconds across all sites. The fifth spacecraft accepted eight trials and rejected zero, so the total trial cap limited this result. Three sites each
received service from multiple spacecraft. Forced recomputation produced
identical schedule and physical-evidence SHA-256 digests. In one paired
comparison the cached run charged 22,876,428 callbacks and the forced run
48,349,772. The cached run spent 240.90 s wall time in scheduling, including
210.17 s awaiting ordered worker results and 30.63 s replanning stale
proposals. Its cumulative worker verification time includes overlapping work
across assets. Four stale replans reused 27 earlier replay outcomes, including rejection evidence.
Both runs peaked at 66,492,322 retained opportunity/session bytes and
processed 99,492,048 bytes cumulatively.

Removing the total trial cap while retaining eight rejected trials per spacecraft
increased verified service to **26 bookings and 520 seconds** on the same
opportunities and with the same wave dispatcher. The weighted score rose
from 9,600 to 15,600. Unmet demand fell from 79,680 to 79,480 seconds.
Spacecraft in input order accepted 12, 1, 1, 1, 10 and 1 insertions.
All six exhausted the repair allowance. This result is still search-budget
limited. Its 40,139,291 callbacks compare with 22,876,428 under the original
cap. This single run took 434.77 s end to end and peaked at 1,666.7 MiB RSS.

The four spacecraft that each booked one service had eight unresolved starts
apiece. All 32 first failures violated `limb_axis`. The failure phase differed
by spacecraft.

| Spacecraft in input order | Initial slew cruise | Initial slew deceleration | Between-service hold | Terminal slew acceleration |
| --- | ---: | ---: | ---: | ---: |
| 2 | 2 | 0 | 6 | 0 |
| 3 | 0 | 0 | 7 | 1 |
| 4 | 7 | 0 | 1 | 0 |
| 6 | 6 | 1 | 1 | 0 |

Initial slews accounted for 16 failures and between-service holds for 15.
The 520 verified seconds are a lower bound at this search effort. The run
ended with eligible starts remaining on every spacecraft.

In a paired six-spacecraft run before narrowing the worker closure, raising the repair allowance from
eight to sixteen added 48 rejected trials across the fleet. Both runs produced
the same schedule and physical-evidence digests, 26 bookings, 520 credited
seconds and six sites served by multiple spacecraft. Each spacecraft reached
its repair allowance in both runs.

| Rejected trials allowed per asset | Bookings | Credited seconds | Replay callbacks | End-to-end wall (s), single run |
| ---: | ---: | ---: | ---: | ---: |
| 8 | 26 | 520 | 35,795,152 | 1,116.37 |
| 16 | 26 | 520 | 43,044,819 | 1,177.15 |

The additional search spent 7,249,667 callbacks for zero additional verified
seconds. The larger-fleet reference uses eight rejected trials per asset.

The first sliding-window implementation captured the coordinator's job-building
function in each worker closure. Passing only the planner and the job reduced
the eight-repair run from 1,116.37 to 429.12 seconds and peak RSS from 3,239.7
to 1,446.6 MiB with identical callback counts and digests. Retired instructions
fell from 17.37 trillion to 8.48 trillion.

In a serial pair using the same production build and search settings, the
dispatchers produced identical bookings and physical evidence. Occupancy is
summed worker time divided by scheduling wall time and four worker slots.
The sliding window retained more opportunity and session bytes while the
whole process used less peak memory.

| Dispatcher, six spacecraft | End-to-end wall (s) | Scheduling wall (s) | Worker occupancy | Callbacks | Peak retained bytes | Peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Wave | 435.62 | 412.17 | 39.7% | 40,139,291 | 66,492,322 | 1,696.6 |
| Sliding window | 429.12 | 406.36 | 36.7% | 35,795,152 | 99,492,048 | 1,446.6 |

The first matched 16-spacecraft pair verified 64 bookings and 1,280 credited
seconds, with identical schedule and physical-evidence digests. End-to-end
wall time was 1,046.38 s for waves and 1,026.06 s for the sliding window.
Measured scheduling wall was 970.06 and 995.29 s respectively. The wave timer
sums scheduling periods after discovery produces each wave. The sliding timer
runs continuously from first dispatch to final commit, including discovery
that overlaps scheduling. Worker occupancy in those intervals was 47.4% and
46.7%. This pair shows a small end-to-end difference and supplies no evidence
of improved worker occupancy.

For 16 spacecraft the sliding window reached eight uncommitted assets and
four active workers. Peak retained opportunity and session data was 132,809,965
bytes, against a 192 MiB limit, over 265,769,000 cumulative bytes. The largest
single spacecraft-day required 16,793,726 bytes. A whole day fits the per-asset
working set for this reference, so scheduling keeps each asset timeline intact.
The compact report was 232,238 bytes.

Before asynchronous replanning, the 64-spacecraft run verified 168 bookings
and 3,360 credited seconds. It processed 1,062,545,649 retained bytes
cumulatively, peaked at 133,060,145 bytes across eight uncommitted assets and
used at most 16,884,908 bytes for any one asset. The compact report was 641,178
bytes. End-to-end wall time was 2,283.51 s and peak RSS was 1,485.7 MiB.

With synchronous replanning, stale proposals occupied the coordinator for
562.30 s across 13 retries at 16 spacecraft and 1,356.83 s across 59 retries
at 64. At 64 spacecraft, the combined discovery and scheduling stage took
2,280.47 s. Discovery pull and setup accounted for 261.18 s, result waits for
659.64 s and ledger commits for 0.056 s. These coordinator times can overlap
worker activity. The updated scheduler dispatches the head's fresh plan to a
worker and continues accepting later work. Only the head can commit. A lost
worker can repeat that fresh plan locally against the same ledger.

In the first asynchronous 16-spacecraft run, both verification digests
matched the synchronous runs. Occupancy rose from 46.7% to 52.4%, while
end-to-end wall time rose from 1,026.06 to 1,052.58 s. The workers performed
15 stale replans and charged 120,838,720 callbacks, compared with 13 and
102,285,643 in the synchronous run. Higher occupancy did not improve
end-to-end time in this pair.

Across the 16 assets, worker time totaled 2,139.66 s, with a median of
128.96 s and a maximum of 252.05 s per asset. At the observed dispatch times,
the strongest lower bound on scheduling wall time was 870.73 s: the last asset
started at 671.86 s and required 198.87 worker-seconds. Total work divided by
four workers gave a weaker bound of 534.91 s. Against those dispatch times,
the occupancy ceiling was 61.4%. Observed occupancy reached 85.3% of this
conditional ceiling. Window capacity and ordered fresh replans determined the
dispatch offsets. The independent work-per-worker lower bound was 534.91 s.

The eight-asset window was full for 650.66 s. The coordinator spent 560.70 s
waiting for window capacity, 79.48 s waiting for a worker slot and 348.93 s
draining the final jobs. These are elapsed coordinator waits during which
workers could be active. Discovery pull and setup took 48.99 s and ledger
commit took 0.024 s. The fresh replans used 785.31 worker-seconds.

At 64 spacecraft, asynchronous replanning produced the same 168 bookings,
3,360 credited seconds, and schedule and physical-evidence digests as
synchronous replanning. End-to-end times were 2,372.32 s and 2,283.51 s
respectively. The asynchronous run performed 63 stale replans and charged
301,368,153 callbacks. It peaked at 133,105,420 retained bytes while processing
1,062,545,649 cumulative bytes. Peak RSS was 1,773.0 MiB.

Per-asset worker time totaled 5,620.01 s, with a median of 59.18 s and a
maximum of 263.59 s. The observed dispatch offsets give a 2,254.83 s lower
bound on scheduling wall time, versus 2,348.42 s observed. Occupancy was 59.8%,
or 96.0% of the ceiling conditional on those offsets. The independent
work-per-worker lower bound was 1,405.00 s. The window was full for 2,133.87 s.
Coordinator waits were 1,965.36 s for window capacity, 84.55 s for worker
slots and 177.86 s draining final jobs. These are single-run observations.

Asynchronous replanning took 2.6% longer end to end at 16 spacecraft and
3.9% longer at 64 in these single runs. At 16 spacecraft, earlier dispatch
produced more stale proposals and increased callbacks by 18%, from 102.3 to
120.8 million. The scheduler keeps asynchronous replanning because the
coordinator can dispatch while a replan runs and a lost replan uses the
tested local recovery path. The measured wall-time costs were within or near
the variation seen in single runs. The serial chain of fresh replans against
successive committed ledgers limits parallelism on this workload.

The global planner collects all discovered opportunities and sessions before
scheduling. For identical discovery inputs its cumulative retained-byte charge
would reach 265,769,000 bytes at 16 spacecraft and 1,062,545,649 at 64.
Both exceed the 192 MiB limit (201,326,592 bytes). The global collector calls
`Admission.check!` on the sum of the previous retained charge and each incoming
batch before adding it, so it must reject these inputs during discovery.
This conclusion follows from the measured payload sizes and the
[global collection admission check](../../lib/orbital/mission_analysis/sparse_discovery.ex).

A matched 16-spacecraft experiment capped each asset's view of outstanding
site demand at the maximum it could deliver. Each site requests 40 seconds.
The cap suppressed zero of 15 stale replans. Both runs charged 120,838,720
callbacks and returned identical schedule and physical-evidence digests.
End-to-end wall time was 1,023.80 s with the original view and 1,031.49 s with
the cap, a 0.75% difference within the observed run variation. The scheduler
retains the original ledger view. Ordered fresh replans remain a limit on
parallelism for this workload.

To reproduce the six-spacecraft reference on macOS, run these commands from
the repository root. The driver prints the schedule and physical evidence
digests, weighted score, per-asset stop reasons and timing counters as JSON.

```sh
packages/orbital_reflector/native/illumination/build
cd packages/orbital_mission_reference
MIX_ENV=prod mix compile
/usr/bin/time -l env MIX_ENV=prod mix run --no-compile \
  ../orbital_bench/dev/benchmark_verified_fleet.exs \
  --illumination-nif ../orbital_reflector/native/illumination/target/release/liborbital_illumination \
  --design illumination --assets 6 --sites 2000 --workers 4 --max-repairs 8
```

Use `--max-repairs 16` for the search-effort sensitivity and `--force-recompute`
for independent replay. The `--loopback` option starts a second local BEAM
node. The `--planner global` and `--planner greedy` options apply the same
verified-credit calculation to the comparison planners.

#### Where the ordered scheduler spends time

These historical measurements precede [parallel audits](#parallel-audits-for-bounded-verified-routes).

On a repeated 16-spacecraft day-service workload, the first uninstrumented
control took 927.21 s end to end, including 911.78 s in scheduling. The first
asset needed 208.02 s. The 15 fresh replans ran in commit order and took
703.31 s in total. Only 0.45 s remained for all gaps in that chain, including
waiting for a worker slot. Across all 31 attempts, 0.62 worker-seconds fell
outside arc screening, selection and verification. At 64 spacecraft the first
plan took 209.93 s and ordered fresh replans took 1,850.96 s, leaving 21.14 s
of 2,082.03 scheduling seconds for all other gaps.

A separate trace matched both control digests and all 120,838,720 callbacks.
For each asset it recorded which proofs remained cached when the proposal
finished, then timed the fresh attempt’s misses that produced cacheable
results. Only 26 of 761 distinct path misses matched a retained proposal key.
They cost 0.133 worker-seconds together. None of 4,481 distinct resource
prefix misses matched. The proposal caches used 5.0 MiB in total and never
evicted an entry. Carrying those caches between workers offers little reuse on
this workload. The existing whole-route memo supplied 38 hits across committed
attempts.

For four of the 15 stale proposals, the last predecessor that changed a site
in the proposal’s snapshot committed at least two places earlier. Those four
fresh attempts consumed 227.20 worker-seconds. Only the portion that can run
before the asset becomes head can shorten the serial chain.

On the six-spacecraft day, a separate diagnostic recorded the next two ranked
alternatives before each verification trial. After a rejection, the next trial
was among those alternatives in all 35 cases across the five fresh replans.
To estimate the available overlap, the calculation let both alternatives start
immediately at each choice, reused the measured verification durations, retained
results only for the same incumbent and assumed zero contention or transfer
cost. This reduced 166.72 s of fresh verification by only 1.34 s. Successful
insertions changed the route and its proof signature. Trials following those
insertions account for much of the verification time.

On the historical six-spacecraft control before sampler preparation,
OTP call-time tracing on the first spacecraft’s worker attributed 8.98% of
traced time to vector dot products, 5.02% to Earth-orientation matrix rotation
and 4.02% to environment dataset validation. These are exclusive shares
among functions traced in the mission-analysis, reflector, foundation and
astrodynamics packages. Tracing increased that worker’s elapsed time from
191.59 to 546.14 s. The diagnostic matched the control’s schedule, physical
digest and callback count; its wall time is excluded from comparisons.

The first spacecraft made 17,393,995 dataset-validation calls. One validated
the dataset, 192,662 hits saw the same heap term, and 17,201,332 hits saw
an equal copy. The validation cache kept the first validated term while the
worker consumed equivalent copies. An untraced hit on the checked-in dataset
took 0.041 µs for the same term and 1.47 µs for a copy, projecting to 25.3 s
of the 191.59 s plan. The epoch cache has a shorter retention period because it records the
dataset supplied on each successful miss. With the prepared sampler, its
dataset check saw the same term on 8,745,417 of 8,745,480 lookups, an equal
copy on the remaining 63, and no mismatches.

#### Campaign dataset validation on the twilight fleet day

The six-spacecraft command above now uses a data-defined illumination
constellation and local-twilight demand (`fleet_day_inputs!`). It verified
38 bookings and 760 credited seconds. The old `day_service_inputs!` workload
verified 26 bookings and 520 seconds. The two workloads and hosts differ,
so the historical 191.59 s first plan is unsuitable as a timing baseline here.

Run the command twice in fresh production VMs, adding
`--profile-first-plan time` and then `--profile-first-plan counts`. Use the
local bounded planner. The benchmark writes the profile as JSON to standard
error and the ordinary report to standard output. The timing mode traces
only the first planning worker with OTP `call_time` across the four packages
above. The counting mode instruments in-memory copies of the modules to
distinguish identical heap terms from equal copies. Its outside-scope counts
cover the entire run. Omit both flags for elapsed-time measurements.

The prepared sampler had already removed repeated validation from the first
plan. The timeline admitted the dataset once and its descriptor reused the
same term once. File evidence, semantic hashing, canonicalization and the
validation functions together took 3,464 µs of 126.18 s exclusive traced
time (0.00275%) in the control. After scoping discovery, the same two
calls accounted for 3,598 µs of 129.03 s (0.00279%). The first worker took
128.39 and 131.30 s under tracing. In both profiles tracing allowed four
early retries instead of two, adding 37,805 attitude callbacks for a total
of 35,122,239. These timings are for attribution only.

In the control, vector dot products accounted for 9.89%, matrix rotation
5.45% and Earth-orientation series lookup 3.49%. The epoch cache compared
the same term 2,155,914 times and an equal copy 150 times, with no mismatches.
A separate pinned tuple match took 0.0016 µs and 1.34 µs respectively
(medians of seven loops of 100,000). That projects to about 3.6 ms including
loop overhead. The full `at/2` function also manages epoch lookup, insertion
and eviction, so its 1.37% exclusive share overstates comparison cost.

The received planning closure contained two copies of the dataset and the
job contained three. Together these occupied 47,600 of 14,344,280 flat heap
bytes across the worker arguments. Median spawn and reply time rose from
4.97 to 5.59 µs with one captured dataset (seven rounds of 1,000). The
provider keeps exact admission checks for caller-supplied values. A claimed
digest alone cannot distinguish a changed sample carrying its old identity.

The remaining repeated preparation was in discovery. Each of six builders
made 28,800 calls through spherical scene geometry and 2,880 for native
interval midpoints. Resolving a discovery shard now opens one bounded epoch
cache, sharing the sampler and rotations between the rotating balls and
illumination bounds. Each builder recorded 14,806 hits, 16,874 misses and
four cache resets. The sampler survives resets. The scope ends before batch
analysis. Site darkness still samples 288 distinct epochs outside a scope,
and setup makes three other calls.

For each spacecraft, fresh tasks built the same shard in control/scoped
order ABBA then BAAB, with one worker and all 2,000 sites. Every complete
bounds term, including the native certificates, matched exactly. Mean time
over 24 builds per configuration fell from 614.2 to 575.6 ms per member
(6.3%). All six per-member medians fell. Sampling task memory at roughly
1 ms intervals gave median peaks of 16.8 and 23.3 MB and maxima of 19.9 and
23.5 MB. Four concurrent tasks at those maxima would use about 80 and 94 MB
respectively, excluding the rest of the VM. The six builds saved about
0.23 worker-seconds in total. Whole-run measurements cannot resolve a saving
that small.

The following untraced comparisons ran serially in fresh production VMs
on an eight-core Apple M1 Pro with 16 GiB RAM, macOS 26.6.2, OTP 29 and
Elixir 1.20.4. Use the six-spacecraft command above, varying `--assets`
and `--design` as indicated. Each row lists control, scoped, scoped and
control runs in that order. The final controls loaded the saved original
screen module. An earlier six-spacecraft control took 45.27 s for the first
plan and 174.84 s overall. The observed ranges overlap.

| Design | Spacecraft | Measurement (s) | Control | Scoped | Scoped | Control |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| Illumination | 6 | First plan | 40.90 | 41.33 | 40.86 | 44.20 |
| Illumination | 6 | Whole run | 167.88 | 169.15 | 168.48 | 175.32 |
| Illumination | 16 | Whole run | 653.39 | 641.13 | 627.29 | 633.93 |
| Mixed | 16 | Whole run | 308.79 | 313.18 | 301.83 | 315.34 |

Within each row, the schedule, physical and science digests matched, as
did replay callbacks by category. The six-spacecraft runs charged 35,084,434
callbacks. At 16 spacecraft the illumination design verified 83 bookings
and charged 158,529,297 callbacks. The mixed design verified 49 bookings
and charged 78,787,547 callbacks. A separate six-spacecraft comparison
with `--workers 1` disabled early retries and matched all 25,904,380
callbacks and the same report digests. The driver also verified the
checked-in input separately after planning. Both its byte and semantic
digests matched across all paired runs.

#### Verified fleet day comparisons

Runs used fresh production VMs on an eight-core Apple M1 with 16 GiB RAM, macOS 15.8, Erlang/OTP 29 and Elixir 1.20.4. Run the six-spacecraft command above with `--assets 16` or `--assets 64`, `--prefetch-batches 2` and `--retained-mib 192`. All configurations used four workers, 2,000 sites, eight repairs and no total-trial override. The control used asynchronous head replanning and the original environment sampler. Runs executed one at a time.

For each configuration, wall times are individual measurements in execution order. Other timing and memory columns are medians. Worker occupancy is summed worker time divided by scheduling wall time and four worker slots. Replans include early attempts that went stale and required another retry at the head.

| Spacecraft | Configuration | End-to-end runs (s) | Median scheduling (s) | Replans | Replay callbacks | Worker-s | Occupancy | Peak RSS (MiB) |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | Control | 927.21, 927.07, 930.88 | 911.78 | 15 | 120,838,720 | 1,887.26 | 51.8% | 1,491 |
| 16 | Early retry | 971.73, 914.37, 933.58 | 917.56 | 25 | 139,454,776 | 2,254.02 | 61.5% | 1,520 |
| 16 | Prepared sampler | 749.18, 740.20, 736.87 | 725.33 | 15 | 120,838,720 | 1,514.82 | 52.2% | 1,434 |
| 16 | Both | 747.09, 734.97, 734.37 | 719.95 | 25 | 139,454,776 | 1,801.09 | 62.4% | 1,505 |
| 64 | Control | 2,098.89, 2,113.55 | 2,089.46 | 63 | 301,368,153 | 4,922.31 | 58.9% | 1,704 |
| 64 | Early retry | 1,961.53, 1,969.57 | 1,948.00 | 106 | 338,231,998 | 5,946.92 | 76.3% | 1,832 |
| 64 | Prepared sampler | 1,702.67, 1,690.80 | 1,681.61 | 63 | 301,368,153 | 3,973.91 | 59.1% | 1,704 |
| 64 | Both | 1,588.59, 1,587.12 | 1,572.31 | 106 | 338,231,998 | 4,860.26 | 77.3% | 1,745 |

The early-retry experiment gave the head first claim on worker capacity, then used one spare slot for the immediate successor if its completed proposal was stale. Each successor could retry early once. Commit still validated its ledger snapshot. All attempts charged the shared mission budget. A tight replay allowance can therefore reject a workload that fits with head-only replanning. The following costs are included in the totals above.

| Spacecraft | Configuration | Early retries | Stale again | Early callbacks | Median early worker-s |
| ---: | --- | ---: | ---: | ---: | ---: |
| 16 | Early retry | 13 | 10 | 41,599,376 | 669.37 |
| 16 | Both | 13 | 10 | 41,599,376 | 525.78 |
| 64 | Early retry | 55–56 | 43 | 100,789,646–102,131,231 | 1,770.16 |
| 64 | Both | 56 | 43 | 102,131,231 | 1,459.35 |

Every configuration verified 64 bookings and 1,280 credited seconds at 16 spacecraft and 168 bookings and 3,360 seconds at 64. The schedule and physical digests matched the controls in every run. At six spacecraft all configurations verified 26 bookings and 520 seconds. The clean six-spacecraft sampler comparison reduced wall time from 381.81 to 309.90 s, first-plan time from 191.59 to 155.31 s and fresh replan time from 174.26 to 138.35 s with exactly 35,795,152 callbacks.

The prepared sampler and one early successor retry reduced median wall time
from 927.21 to 734.97 s at 16 spacecraft (20.7%) and from 2,106.22 to
1,587.86 s at 64 (24.6%). Compared with the prepared sampler alone, the early
retry saved a further 108.88 s at 64, exceeding the larger within-configuration
range of 11.87 s. At 16, the 5.23 s difference was within the 12.72 s range.
The combined configuration charged 15.4% more callbacks at 16 and 12.2% more
at 64 than the control. Its six-spacecraft run took 308.01 s and charged
43,683,272 callbacks across eight replans.

The scheduler keeps both changes. Ordered verification still limits wall time
when successive assets compete for the same sites. The control profiles left
little time to recover by prioritizing a ready head or reusing setup, little
overlap in the proposal’s path and resource proofs, and little savings from
trying alternative insertions concurrently. Preparing the environment sampler
shortens each plan. An early successor retry can overlap that work with the
current head at the cost of more callbacks.

### Full-day capacity

The local envelope allowed 600 s end to end and 8,192 MiB of child RSS. The 16-spacecraft
observation used the initial batch-dispatch implementation with a 16 MiB result credit.
Subsequent runs used a 32 MiB credit. Other resource limits are listed in the admission
example. All sizes used the same nested inputs, certified-interiors workload, 2,000 sites
and four workers. A completed analysis includes path/resource findings and can deliver zero
verified service.

| Spacecraft | Preparation (s) | Discovery (s) | Scheduling incl. replay (s) | Wall (s) | Peak child RSS (MiB) |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | 10.79 | 81.91 | 21.26 | 126.79 | 2,044.0 |
| 48 | 1.89 | 247.42 | 38.07 | 315.85 | 3,952.1 |
| 64 | 3.01 | 321.94 | 47.10 | 412.10 | 4,058.4 |

| Spacecraft | Windows | Grid samples | Retained bytes | Spool bytes | Replay calls | Report bytes |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | 41,676 | 18,687,347 | 265,769,000 | 16,135,808 | 378,792 | 522,977,123 |
| 48 | 124,981 | 56,025,844 | 797,054,430 | 48,407,424 | 389,041 | 1,547,642,863 |
| 64 | 166,606 | 74,690,357 | 1,062,545,649 | 64,543,232 | 390,801 | 2,059,629,644 |

The largest completed full-day analysis under this envelope used 64 spacecraft and
returned zero verified service. Its retained payload matched the 64-spacecraft prefix
of the full fleet exactly.

The reference adapter defers screening geometry at the larger fleet sizes, moving work
from preparation to discovery. Initially final limb replay also reconstructed the entire
deferred site and optical index. The 48-spacecraft run built 96 sets of native interior
certificates. Restricting limb replay to its motion balls reduced the count to 48. Across
these two observations, final horizon wall time (phase start to final resources) went
from 33.99 s to 2.53 s. End-to-end time went from 362.32 s to 315.85 s and peak child RSS
from 3,085.5 to 3,952.1 MiB. All five digests, windows and cumulative charges matched.

### FleetDay-6000 admission

On the remeasured whole-fleet baseline, the first grant arrived at 165.99 s and its
result at 180.43 s. Trajectory preparation ran from 0.086 to 163.636 s, leaving
2.35 s for screen setup, attitude policy and the first grant. The earlier capacity
run summarized in the table below reached its first grant at 258.37 s.
After 64 spacecraft, the coordinator had charged 1,062,545,649 retained bytes. Spacecraft
65 would have raised that to 1,079,081,542 bytes against the 1,073,741,824-byte limit.
The driver recorded a mission-scoped `retained_bytes` rejection at the discovery stage.
Total wall time was 566.21 s and peak child RSS was 2,522.6 MiB. The first 64 accepted
batches settled at 0.216 spacecraft-days/s from the first grant. Final scheduling and replay
require the global opportunity set and had not begun.

| Settled spacecraft | Seconds from preparation | Charged coordinator payload (bytes) |
| ---: | ---: | ---: |
| 1 | 272.79 | 16,624,119 |
| 16 | 335.27 | 265,769,000 |
| 32 | 412.60 | 531,382,818 |
| 48 | 487.13 | 797,054,430 |
| 64 | 554.19 | 1,062,545,649 |

The in-memory control retained every opportunity and its nonempty pair session.
The [complete fleet days](#complete-fleet-days-at-6000-spacecraft) use disk partitions and publish the final directory.

### Slot-time preparation and incremental publication

These comparisons use the same 2,000 sites, day-long horizon, 40 seconds of demand
per site, 30-second RK4 J2 anchors, certified interiors and four-worker admission
envelope. The host was an eight-core Apple M1 with 16 GiB RAM, macOS 15.8,
OTP 29.0.5 and Elixir 1.20.4. Each measurement starts a fresh production VM.
The driver allows 600 seconds and 8,192 MiB child RSS. To write a report and
verify all five science digests, run from the repository root with the admission
limits given above saved as JSON in `envelope.json`:

```sh
python3 packages/orbital_bench/dev/timed_refined_fleet.py 64 \
  --admission envelope.json --workers 4 --sites 2000 --duration-s 86400 \
  --anchor-step-s 30 --coarse-scan-s 30 --time-blocks --certified-interiors \
  --demand-seconds 40 --rss-limit-mib 8192 --timeout-s 600 \
  --illumination-nif packages/orbital_reflector/native/illumination/target/release/liborbital_illumination \
  --report-stream opportunities.jsonl.gz
```

Use `--plain-report` with `--report-stream` to write uncompressed records.
For the assembled-file control, replace both options with
`--assembled-output report.json` and choose a fresh path. Whole-driver wall
time and child peak RSS include digest verification. The streaming benchmark
reconstructs the full report for verification after closing the output file.
Production publication finishes before this reconstruction.

In the 16-spacecraft assembled report, 41,676 decisions and 41,676 opportunities
accounted for 259.9 MB and 254.1 MB of JSON respectively. Together they comprised
about 99% of the report. A decision's attached window evidence is already present
in the opportunity row. The incremental writer records the opportunity ID and the
reader restores the attachment when a caller requests the full report.

The single-asset sampler microbenchmark repeatedly queried eight anchor epochs in
one disk-backed trajectory block. Across ten sets of 100,000 calls, median projected
sampler cost went from 0.26 to 0.29 µs/call and global replay from 0.26 to
0.32 µs/call. Alternating two assets exercised the disk-block cache miss path.
In five matched sets of 2,000 calls, global replay medians were 143 µs/call with
eager preparation and 122 µs/call with slot-time preparation. The ranges
overlapped. These are lookup costs on this host, separate from fleet throughput.

In the first comparison, spacecraft were propagated on the coordinator. At 64 spacecraft, the following are medians of two fresh VMs per implementation.
The second pair ran in reverse order. Elapsed times are seconds.

| Preparation | First grant | First result | Discovery | Scheduling | Worker occupancy | Coordinator prep share | Planner including its output¹ | Whole driver | Peak child RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| eager | 3.13 | 19.33 | 303.63 | 51.26 | 97.23% | — | 366.41 | 436.83 | 5,123.35 |
| on demand | 1.18 | 17.80 | 283.10 | 49.02 | 96.72% | 4.32% | 348.62 | 417.28 | 5,820.00 |

¹ The eager planner returns an assembled term. The on-demand planner finishes the gzip file before returning. One eager driver run also wrote the assembled JSON file outside planner time. Whole-driver figures include verification and combine these different output paths.

| Spacecraft | Output | File bytes | Publication (s) | First publication RSS (MiB) | Peak publication RSS (MiB) | Peak RSS through publication (MiB) |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 16 | Assembled JSON | 519,750,452 | 10.74 | 3220.6 | 5141.5 | 5,141.5 |
| 16 | Linked gzip | 42,774,330 | 3.93 | 810.6 | 810.6 | 1,810.4 |
| 32 | Assembled JSON | 1,029,491,561 | 27.15 | 2186.3 | 5436.3 | 5,436.3 |
| 32 | Linked gzip | 84,552,971 | 7.67 | 1958.0 | 1958.0 | 2,654.3 |
| 64 | Assembled JSON | 2,048,641,207 | 83.23 | 4375.9 | 5832.0 | 5,832.0 |
| 64 | Linked gzip | 168,099,632 | 16.21 | 2828.7 | 3020.3 | 4,268.4 |
| 64 | Linked plain | 1,077,739,762 | 13.96 | 2432.6 | 2442.6 | 3,440.8 |

Peak RSS through publication includes input preparation, discovery, scheduling, replay and output. It excludes benchmark summary, full-report reconstruction and hash verification. One-second sampling includes pages retained from earlier stages and can miss short allocations.

| Fleet of 6,000 | First grant (s) | First result (s) | Settled 16 (s) | Settled 32 (s) | Settled 64 (s) | Wall through rejection (s) | Peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Eager | 165.02 | 179.28 | 231.90 | 294.96 | 422.08 | 434.53 | 2,084.90 |
| On demand | 2.14 | 17.68 | 69.49 | 139.04 | 277.90 | 290.62 | 2,578.85 |

In the second 64-spacecraft streaming run, the coordinator spent 13.24 s preparing trajectories during discovery. The slowest preparation took 1.669 s. Preparation capacity was 4.83 spacecraft/s against 0.226 consumed spacecraft/s. Coordinator preparation occupied 4.7% of discovery wall time. All 64 spacecraft were prepared and the high-water mark was 4 open slots. The first eager observation briefly shared the host with other development work. The paired timings are host observations.

With one worker and six spacecraft, two pairs in opposite order gave median whole-driver times of 96.12 s eager and 116.23 s on demand. Median OS peaks were 1,345 and 1,627 MiB respectively. Median discovery rose from 72.1 to 91.8 s, including 71.8 and 90.5 s of worker busy time. Coordinator trajectory preparation consumed less than 1.0 s in each on-demand run. The smaller one-worker workload regressed even though the four-worker, 64-spacecraft median improved. All five science digests matched across one and four workers and both implementations. The reconstructed 64-spacecraft stream also matched all five eager digests.

All four large-fleet attempts stopped on the same discovery charge of 1,079,081,542 bytes against the 1,073,741,824-byte mission limit.
In the final on-demand attempt, common input preparation reached discovery at 1.103 s, the first prepared spacecraft opened its slot at 1.302 s, and the worker received its first grant at 2.142 s. The next slot opened at 2.260 s.
The last attempt opened 68 preparation slots before rejection. The largest observed outstanding count was 4.

At 64 spacecraft, gzip reduced linked-record output by 84.4%. The linked plain file took 13.96 s to publish and gzip took 16.21 s in the first observation. These times exclude reading the file back.

In the full gzip runs, RSS rose by 0.0, 0.0, 191.6 MiB during publication at 16, 32 and 64 spacecraft. The other 64-spacecraft run rose by 257.0 MiB. The full-VM rise was larger at 64. These samples do not demonstrate constant VM RSS.

A separate publisher-only control repeated one real opportunity and decision row, sharing the input row terms. Each fresh VM allocated the row lists and collected garbage before measurement. The gzip writer acknowledged bytes in memory. At 41,676, 83,320, 166,606 row pairs, peak RSS rose above the prepared input by 4.6, 6.9, 11.4 MiB respectively, sampled every 100 ms. File I/O, upstream scheduling and full-report reconstruction are outside this control.
Coordinator process memory sampled every 100 ms rose above its starting value by 3.0, 3.4, 4.3 MiB. After the input went out of scope, an explicit garbage collection reduced the process to 14.4 KiB at all three sizes. Process memory includes the process heap and excludes shared VM allocator pages.

A second control loaded each complete streamed report in a fresh VM, removed reconstructed evidence copies from decision/activity rows, and explicitly collected garbage before writing the linked gzip file through a delayed file writer. At 16, 32 and 64 spacecraft, sampled RSS rose above the prepared input by 173.4, 88.9, 154.6 MiB. Corresponding coordinator process memory rises were 315.9, 244.2 and 1,131.5 MiB. After collection with publication complete, the coordinator occupied 1.5 MiB in each run. The fourfold increase in file size produced no corresponding rise in incremental resident memory in this control. The larger process heap at 64 spacecraft shows that VM heap allocation still depends on the live input and garbage-collection history. The writer bounds the working data for encoding to a frame plus the compact manifest. An individual row can itself be large.

The complete VM can retain scheduler heap pages during publication. Reconstructing the full streamed report in the first 64-spacecraft run reached 4,929 MiB sampled RSS, and subsequent verification reached 5,361 MiB. The production writer avoids these steps.

### Isolating trajectory and screen preparation

On the six-spacecraft, one-worker day, both eager and deferred discovery built exactly six full optical/site screens. Per-spacecraft build times were 0.61–0.65 s eager and 0.61–0.67 s deferred. An isolated-builder diagnostic reduced discovery worker busy time from 86.11 to 74.83 s, compared with 75.23 s eager. Building on a short-lived heap releases temporary site and optical geometry before the long-lived worker starts scanning. Full screen construction did not recur during scheduling or replay.

Trajectory tasks run serially on the reference host. For the small-fleet workload the discovery worker starts its own builder task, which can overlap other spacecraft. Remote workers build from the portable anchor shard. The table uses one worker at six spacecraft and four workers at the larger sizes. Times are seconds in fresh production VMs.

| Spacecraft | Preparation + discovery, eager → pipeline | Discovery, eager → pipeline | Worker busy sum, eager → pipeline | First grant, eager → pipeline | Peak RSS through publication, assembled → gzip (MiB) |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 6 | 77.52 → 77.79 | 72.97 → 77.65 | 72.65 → 76.71 | 4.91 → 1.11 | — |
| 16 | 76.86 → 64.17 | 66.03 → 64.03 | 258.07 → 239.28 | 11.40 → 1.10 | 5,141.50 → 1,815.70 |
| 32 | 143.67 → 132.88 | 121.21 → 132.73 | 473.58 → 508.43 | 23.17 → 1.12 | 5,436.30 → 2,417.90 |
| 64 | 284.89 → 290.93 | 282.92 → 290.78 | 1,109.25 → 1,127.52 | 3.15 → 1.14 | 5,832.00 → 3,044.80 |

The assembled-file RSS controls at 16 and 32 spacecraft ran separately from the repeated eager timing controls. The remote loopback fixture counted three screen resolutions on the peer for its three spacecraft. Its complete report equaled the eager local report.

At six spacecraft the new preparation-plus-discovery time was within 0.3 s of eager, and whole-driver wall was 97.29 versus 98.52 s. At 32 spacecraft the other pipeline observation took 157.95 s in discovery. In that run the first twelve spacecraft accounted for most of the extra time. The last four waves settled about 16 s apart. The repeated pair is shown in the table. A separate four-worker trace counted 32 full builds on 32 builder processes, taking 28.16 worker-seconds in total (0.88 s per spacecraft). Removing that measured build time from 502.31 worker-seconds left 474.15 s of discovery worker time, compared with 473.58 s eager. The 32-spacecraft discovery-only increase exceeded the 5.61 s estimated by dividing eager preparation by four. Including preparation, the pipeline finished this stage 10.79 s earlier. Replay built the limb-only geometry once per spacecraft on the coordinator (0.89 s summed); it did not rebuild any full optical/site screen.

On the 6,000-spacecraft pair, first grant was 169.89 s eager and 2.07 s with supervised preparation. Whole-driver peak RSS was 1,803.7 and 1,658.6 MiB respectively. Both stopped on spacecraft 65 at the same 1,079,081,542-byte retained charge. Wall time through rejection was 449.81 and 322.83 s. The pipeline prepared 68 spacecraft with at most 4 outstanding. Before isolating trajectory heaps the same pipeline peaked at 2,313–2,845 MiB.

At 64 spacecraft the isolated pipeline wrote 168,099,632 bytes in 16.26 s. The whole-driver OS peak of 5,694.5 MiB includes subsequent reconstruction and hash verification. All five science digests matched at each completed size.

### Partitioned global shared-demand scheduling

The coordinator appends ordered batches of nonempty pairs to a single run-local scratch file. A frame holds a compact routing index and the corresponding full
opportunities, keys and packed sessions. Both sections use ETF level-1 compression.
The in-memory directory records contiguous byte ranges for spacecraft. The route
scan reads those ranges in lexicographic asset-ID order, which determines priority
at contested sites. Up to twelve eligible windows across the fleet still use the
joint search. Larger inputs use the existing per-asset route calculation against
the running site ledger. Physical evaluation and endpoint verification receive the
full records and sessions for proposed placements. Publication scans discovery
order for opportunities and then uses the index to emit skipped decisions after
the physical decisions. A worker result still uses the uncompressed result credit.

In an instrumented 16-spacecraft day, all 16 ledger waves had one spacecraft.
The route proposed 2,739 windows from 2,315 distinct asset/request pairs.
The 41,676 opportunities and 17,234 nonempty pairs accounted for the following
uncompressed ETF charges on the in-memory control. Field sizes include their
ETF framing, so stand-alone field measurements do not sum to the enclosing
record size.

| Data | Bytes | Average |
| --- | ---: | ---: |
| Whole retained charge | 265,769,000 | 6,377 B/opportunity |
| Opportunity lists | 255,078,210 | 6,121 B/opportunity |
| Window evidence values | 245,381,632 | 5,888 B/opportunity |
| Opportunity IDs | 1,828,916 | 44 B/opportunity |
| Packed sessions | 10,158,516 | 589 B/nonempty pair |
| Remaining pair keys and framing | 532,274 | 31 B/nonempty pair |

Batch encoding of the same records used 265,751,878 uncompressed bytes.
The shared-term heap measurement was 259,936,760 bytes. Compressed batches
used 37,120,038 bytes (891 B/opportunity, 14.0% of uncompressed ETF).
Summed across the workers, encoding took 1.278 s, writes took 0.029 s,
and reading and decoding immediately after writing took 0.829 s. These
measurements include filesystem caching. They correspond to 208 MB/s of
input for encoding, 1.30 GB/s of compressed writes and 321 MB/s of decoded
output. The production spool adds a compact index and frame headers.

The timed driver accepts `--publication-only` with `--report-stream` for sizes
where reconstructing the completed report would exceed the benchmark VM's
memory. This mode returns the final manifest checksum, table counts and actual
published bytes after closing the file. The ordinary benchmark reconstructs
the file and computes the five science digests. Set an explicit `--timeout-s`
for runs longer than the default 600 seconds.

Two fresh-VM pairs at 64 spacecraft ran in opposite order. All five science
digests matched in both pairs, and the gzip files were byte-identical
(168,099,632 bytes). Each run proposed 2,793 windows. The first partitioned
run preceded the additional charge for skipped-request IDs; the second
includes that reservation.

| 64-spacecraft day | In memory, first | Partitioned, second | Partitioned, first | In memory, second |
| --- | ---: | ---: | ---: | ---: |
| Whole driver wall (s) | 367.16 | 362.26 | 366.09 | 364.03 |
| Discovery (s) | 247.49 | 250.65 | 251.78 | 247.06 |
| Scheduling including physical evaluation (s) | 44.71 | 32.38 | 33.56 | 42.69 |
| Partition routing and proposal loading within scheduling (s) | — | 2.65 | 2.61 | — |
| Request summary fold (s) | — | 0.032 | 0.039 | — |
| Publication (s) | 15.06 | 20.10 | 20.23 | 14.96 |
| Partition construction, encoding and writing (s) | — | 6.25 | 6.36 | — |
| Partition payload reads including decoding (s) | — | 4.89 | 4.92 | — |
| Peak admitted resident bytes | 1,062,545,649 | 35,776,558 | 35,800,800 | 1,062,545,649 |
| Opportunity spool bytes | 0 | 150,911,265 | 150,911,265 | 0 |
| Sampled peak RSS through production publication (MiB) | 3,861.6 | 1,241.5 | 1,124.1 | 4,162.4 |
| OS peak child RSS including reconstruction and hashing (MiB) | 6,465.9 | 6,784.0 | 6,659.0 | 6,545.0 |

The wall-time ranges overlap. Reading the partition payloads increased
publication time by about 5 s, a 34% increase over the in-memory control.
See the [complete fleet days](#complete-fleet-days-at-6000-spacecraft) for publication at scale.

Scheduling including physics averaged 43.70 s on the
control and 32.97 s on the branch. The measurements do not isolate a cause
for that difference.

Per-asset routing and proposal loading together
took less than 1% of whole-driver wall time, including the second scan of
the compact index to locate proposals. All four runs used 64,543,232 bytes
of trajectory disk and made 390,801 replay callbacks.

On the 8-core M1 with 16 GiB RAM, the 6,000-spacecraft control reached spacecraft
65 after 236.36 s and requested 1,079,081,542 retained bytes against the
1,073,741,824-byte limit. Peak child RSS was 2,646.6 MiB. The partitioned run
used the same four-worker envelope and the separate 48 GiB opportunity-disk
allowance. At its 600 s deadline it had reached spacecraft 172, with a peak
discovery charge of 17,318,679 bytes and peak child RSS of 693.8 MiB.
Spacecraft 64, 128 and 172 reached admission at 223.79, 445.47 and 598.03 s
from preparation. The stored opportunities occupied 386.8 MB at spacecraft 164.
Scheduling and report publication had yet to start on either capped run.

The 128-spacecraft in-memory control also rejected spacecraft 65 at
1,079,081,542 bytes, in 257.91 s with 2,663.8 MiB peak child RSS.
At 128 spacecraft the partitioned run completed in 588.41 s and published
333,263 opportunities, 333,263 selection decisions and zero accepted activities.
The 335,273,927-byte gzip file matched its manifest size. Peak resident charge
was 35,873,700 bytes and peak child RSS was 1,440.5 MiB through completion.
Opportunity partitions occupied 301,895,252 bytes and trajectory blocks occupied
129,086,464 bytes. Opportunity generation took 497.82 s, scheduling including
physical evaluation 50.53 s, and publication 38.92 s. The 3.41 s spent selecting
and loading proposals is included in scheduling. The driver skipped reconstruction
for this run.

| Spacecraft | Nonempty opportunity rows | Peak resident charge (bytes) | Opportunity spool (bytes) |
| ---: | ---: | ---: | ---: |
| 6 | 15,612 | 34,262,655 | 14,135,110 |
| 16 | 41,676 | 35,339,199 | 37,748,687 |
| 64 | 166,606 | 35,800,800 | 150,911,265 |
| 128 | 333,263 | 35,873,700 | 301,895,252 |

The 34–36 MB resident charge includes the retained proposals and sessions,
request and site metadata, the compact index, and space for decoding a
spacecraft batch. Shared-site demand caps the proposal set on these runs, and
each spacecraft generates roughly the same number of opportunities. More
demand can retain more proposals, and a denser batch needs more decode space.

The 6- and 16-spacecraft completed reports also matched the in-memory control
byte for byte in gzip form, including request summaries and physical decisions.
On the separate bounded verified-service workload, the six-spacecraft run
preserved 26 bookings and 520 credited seconds. The 16-spacecraft run preserved
64 bookings and 1,280 credited seconds. Schedule and physical digests matched
their controls at both sizes.

A second 6,000-spacecraft run with the same resident and opportunity-disk
limits was stopped deliberately during discovery. At the last 30-second
sample, 3,510.7 s after monitoring began, 1,003 spacecraft batches had
reached admission and the partition file occupied 2,368,798,749 bytes. The
largest resident charge seen by this sampler was 20,231,605 bytes. The manual
stop left no final RSS summary or published report. The 600 s run provides
the measured peak RSS above.

The [complete fleet days](#complete-fleet-days-at-6000-spacecraft) measure both twilight geometries.

## Sampled path verification

The independent winner audit revisits each selected route and the final
horizon on all requested meshes. Its path time includes state generation,
attitude, rule evaluation, caches, proof admission and evidence. The
[attitude guide](attitude_planning.md#batched-sampled-replay) describes the
optional kernel, numerical guards, budget semantics and scalar fallbacks.

### Where the work went

On six illumination spacecraft and 2,000 sites, exclusive call-time traces
of the first planning worker and its separate audit gave 6.06 and 61.38
seconds. Dot products accounted for 8.93% and 10.06%, matrix rotations
4.41% and 5.40%, and the Earth orientation modules 18.71% and 25.26%.
Only 0.74% of 1,032,759 audit environment lookups hit the epoch cache.
The two rule entry points together spent 0.53 seconds of exclusive audit
time across 1,571,272 callbacks. Use `--profile-first-plan time` and
`--profile-first-plan audit` in separate VMs to distinguish the two jobs.

An independent timer run across all workers measured about 98,000 rule
callbacks per path worker-second. Long fixed holds in the audit alone
took 87.60 of 93.58 path worker-seconds (93.6%). This explains why the
kernel starts from packed propagation anchors and returns decisions and
margins for a complete chunk. The reference engine uses the same chunks,
charges and cache policy. It calls the original state sampler and
`evaluate/4` on each unproved rule, with phase admission for proven rules.
Both engines bypass per-sample result caching and evidence substitution
inside eligible interiors. Scalar review owns all published evidence.

### Reproduction

Build `orbital_reflector/native/illumination/build` and
`orbital_mission_analysis/native/platform/build` from `packages`. From `orbital_mission_reference`, run one case
per fresh production VM.

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_verified_fleet.exs \
  --illumination-nif ../orbital_reflector/native/illumination/target/release/liborbital_illumination \
  --design illumination --assets 16 --sites 2000 --workers 4 \
  --max-repairs 8 --prefetch-batches 2 --retained-mib 192 \
  --path-kernel native --platform-nif ../orbital_mission_analysis/native/platform/target/release/liborbital_platform
```

Replace the last line with `--path-kernel reference` for the matched
control. Both enable moving limb certificates by default in this benchmark.
Use `--no-moving-limb` to isolate them. The bounded planner covers 24 hours.
I and M denote `illumination` and `mixed`, followed by the spacecraft count.
The host was an eight-core M1 Pro with 16 GiB, macOS 26.6.2, OTP 29.0.5,
Elixir 1.20.4 and Rust 1.100.0.

The **main** rows are the uninstrumented starting revision. **Timed** adds
the path timers and counters to that revision. **Coverage** adds only the
validated provider shortcut. **Control** and **native** include batching,
moving certificates and the common mesh changes. Discovery includes setup.
Coordinator includes waiting. Verification sums committed and speculative
proposal verification. Audit includes all independent replay work. Times
are seconds, with verification and audit in worker-seconds. Concurrent
stages overlap. Path M and Total M give millions of path and total replay
charges, including bulk reservations.

| Case | Run | Wall | Discovery | Coordinator | Verification | Audit | Path M | Total M |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| I16 | main | 194.85 | 18.76 | 175.91 | 238.50 | 341.69 | 29.10 | 44.67 |
| I16 | timed | 192.10 | 18.95 | 172.96 | 232.66 | 355.31 | 29.08 | 44.14 |
| I16 | coverage | 163.01 | 19.09 | 143.72 | 239.57 | 302.89 | 29.13 | 44.25 |
| I16 | control | 140.92 | 18.86 | 121.86 | 254.76 | 165.73 | 30.96 | 47.28 |
| I16 | native | 129.71 | 18.93 | 110.57 | 256.68 | 78.23 | 30.98 | 47.35 |
| M16 | main | 210.08 | 14.79 | 195.11 | 218.21 | 315.82 | 26.44 | 42.05 |
| M16 | timed | 219.71 | 14.98 | 204.53 | 227.78 | 341.08 | 26.44 | 42.05 |
| M16 | coverage | 208.31 | 14.91 | 193.21 | 224.48 | 284.61 | 26.44 | 42.06 |
| M16 | control | 180.27 | 14.81 | 165.27 | 219.59 | 160.99 | 29.42 | 45.09 |
| M16 | native | 165.10 | 14.76 | 150.15 | 218.70 | 76.72 | 29.41 | 45.09 |
| I64 | main | 584.25 | 71.72 | 512.32 | 628.55 | 1438.27 | 111.19 | 155.92 |
| I64 | timed | 588.67 | 72.86 | 515.59 | 662.78 | 1428.52 | 111.47 | 157.64 |
| I64 | coverage | 572.16 | 72.45 | 499.49 | 714.43 | 1222.19 | 111.66 | 160.15 |
| I64 | control | 412.68 | 74.14 | 338.31 | 667.82 | 670.51 | 118.64 | 166.01 |
| I64 | native | 405.79 | 71.24 | 334.34 | 777.44 | 318.88 | 119.23 | 172.32 |
| M64 | main | 749.08 | 62.39 | 686.48 | 1126.47 | 1420.87 | 105.12 | 171.89 |
| M64 | timed | 710.06 | 60.09 | 649.75 | 1047.89 | 1340.55 | 105.05 | 171.55 |
| M64 | coverage | 732.40 | 59.95 | 672.24 | 1113.65 | 1215.93 | 105.08 | 173.40 |
| M64 | control | 614.98 | 60.60 | 554.17 | 1100.68 | 688.32 | 126.81 | 196.65 |
| M64 | native | 659.18 | 60.37 | 598.59 | 1218.94 | 328.76 | 127.03 | 203.61 |

### Path time by caller

All entries are worker-seconds. Proposal includes speculative verification
and proposal horizon checks. Audit route and horizon are separate parts
of the independent winner audit. The last column includes all callers.

| Case | Run | Proposal | Probes | Audit route | Audit horizon | Audit total | All |
|---|---:|---:|---:|---:|---:|---:|---:|
| I16 | timed | 12.35 | 0.51 | 225.88 | 58.92 | 284.81 | 297.66 |
| I16 | coverage | 13.34 | 0.46 | 184.09 | 48.81 | 232.90 | 246.71 |
| I16 | control | 13.02 | 0.46 | 77.83 | 18.49 | 96.32 | 109.80 |
| I16 | native | 12.97 | 0.46 | 6.65 | 0.50 | 7.15 | 20.58 |
| M16 | timed | 7.07 | 0.34 | 215.37 | 54.14 | 269.51 | 276.92 |
| M16 | coverage | 7.22 | 0.31 | 172.07 | 41.96 | 214.03 | 221.56 |
| M16 | control | 7.17 | 0.32 | 74.87 | 17.03 | 91.90 | 99.39 |
| M16 | native | 6.92 | 0.33 | 5.88 | 0.46 | 6.35 | 13.60 |
| I64 | timed | 40.93 | 1.70 | 886.81 | 250.45 | 1137.26 | 1179.89 |
| I64 | coverage | 45.80 | 1.60 | 727.78 | 202.77 | 930.56 | 977.95 |
| I64 | control | 39.32 | 1.44 | 302.54 | 77.82 | 380.37 | 421.13 |
| I64 | native | 47.12 | 1.76 | 24.79 | 2.07 | 26.86 | 75.74 |
| M64 | timed | 52.71 | 2.04 | 872.40 | 185.51 | 1057.91 | 1112.66 |
| M64 | coverage | 56.98 | 1.87 | 763.75 | 158.06 | 921.80 | 980.65 |
| M64 | control | 53.73 | 1.89 | 342.63 | 60.80 | 403.44 | 459.05 |
| M64 | native | 57.11 | 2.06 | 36.98 | 1.70 | 38.68 | 97.85 |

### Time by path kind

These worker-seconds sum across callers. Long holds exceed ten seconds,
short holds include the boundary, and multi denotes unpartitioned
multi-phase grids.

| Case | Run | Long hold | Short hold | Moving | Multi | Activity | Probe |
|---|---:|---:|---:|---:|---:|---:|---:|
| I16 | timed | 280.36 | 1.58 | 10.35 | 3.60 | 1.27 | 0.51 |
| I16 | coverage | 228.46 | 1.71 | 10.79 | 3.94 | 1.36 | 0.46 |
| I16 | control | 92.77 | 1.67 | 9.84 | 3.81 | 1.26 | 0.46 |
| I16 | native | 3.02 | 1.71 | 10.17 | 3.90 | 1.32 | 0.46 |
| M16 | timed | 265.37 | 1.02 | 7.35 | 2.01 | 0.83 | 0.34 |
| M16 | coverage | 209.91 | 1.09 | 7.27 | 2.13 | 0.85 | 0.31 |
| M16 | control | 88.49 | 1.05 | 6.66 | 2.07 | 0.80 | 0.32 |
| M16 | native | 2.54 | 1.03 | 6.73 | 2.14 | 0.83 | 0.33 |
| I64 | timed | 1121.79 | 5.87 | 36.41 | 9.93 | 4.19 | 1.70 |
| I64 | coverage | 914.88 | 6.51 | 39.18 | 11.07 | 4.72 | 1.60 |
| I64 | control | 367.04 | 5.80 | 32.68 | 10.19 | 3.98 | 1.44 |
| I64 | native | 11.92 | 6.94 | 38.56 | 11.82 | 4.75 | 1.76 |
| M64 | timed | 1028.80 | 7.23 | 51.70 | 16.75 | 6.14 | 2.04 |
| M64 | coverage | 891.18 | 7.66 | 53.98 | 18.83 | 7.13 | 1.87 |
| M64 | control | 378.36 | 7.61 | 46.50 | 18.24 | 6.46 | 1.89 |
| M64 | native | 11.41 | 8.13 | 49.73 | 19.51 | 7.01 | 2.06 |

### Throughput and parity

All four native runs reproduced the Elixir control's science, schedule
and physical digests, bookings, credited seconds and complete spacecraft
records. All of these also matched the unmodified starting revision.
The table gives millions of requested decisions and rates per worker-second.
Gains are multiples of the timed starting rate, calculated before rounding.

| Case | Run | Audit M | Audit M per s | Audit gain | All M | All M per s | All gain |
|---|---:|---:|---:|---:|---:|---:|---:|
| I16 | timed | 45.75 | 0.16 | 1.00 | 48.31 | 0.16 | 1.00 |
| I16 | coverage | 45.75 | 0.20 | 1.22 | 48.45 | 0.20 | 1.21 |
| I16 | control | 45.75 | 0.48 | 2.96 | 48.50 | 0.44 | 2.72 |
| I16 | native | 45.75 | 6.40 | 39.85 | 48.56 | 2.36 | 14.54 |
| M16 | timed | 43.93 | 0.16 | 1.00 | 45.42 | 0.16 | 1.00 |
| M16 | coverage | 43.93 | 0.21 | 1.26 | 45.42 | 0.21 | 1.25 |
| M16 | control | 43.93 | 0.48 | 2.93 | 45.51 | 0.46 | 2.79 |
| M16 | native | 43.93 | 6.92 | 42.45 | 45.48 | 3.34 | 20.39 |
| I64 | timed | 176.13 | 0.15 | 1.00 | 184.41 | 0.16 | 1.00 |
| I64 | coverage | 176.13 | 0.19 | 1.22 | 184.95 | 0.19 | 1.21 |
| I64 | control | 176.13 | 0.46 | 2.99 | 184.43 | 0.44 | 2.80 |
| I64 | native | 176.13 | 6.56 | 42.34 | 186.50 | 2.46 | 15.75 |
| M64 | timed | 188.58 | 0.18 | 1.00 | 199.80 | 0.18 | 1.00 |
| M64 | coverage | 188.58 | 0.20 | 1.15 | 199.87 | 0.20 | 1.14 |
| M64 | control | 188.58 | 0.47 | 2.62 | 200.55 | 0.44 | 2.43 |
| M64 | native | 188.58 | 4.88 | 27.35 | 201.40 | 2.06 | 11.46 |

| Case | Bookings | Native ticks | Flagged ambiguous | Moving spans | Limb skips | Cache hits |
|---|---:|---:|---:|---:|---:|---:|
| I16 | 186 | 15,000,583 | 0 | 38,109 | 631,681 | 901,041 |
| M16 | 161 | 14,392,534 | 0 | 25,211 | 451,727 | 537,370 |
| I64 | 664 | 57,870,559 | 0 | 141,002 | 2,386,469 | 3,195,933 |
| M64 | 1,168 | 61,038,153 | 0 | 183,755 | 3,420,393 | 4,443,034 |

Audit gain compares requested rule decisions per path worker-second with
the timed starting revision. A requested decision counts once whether
computed, cached or established by proof. A probe requests one rule.
Each ordinary fleet tick requests three. The audit totals match exactly
across engines. The aggregate includes proposals, speculative work,
probes and final horizons. Speculation changes with worker timing, so
both gains use each run's actual decision count. The starting revision
charged 94–98 thousand path callbacks per path worker-second. Bulk
reservations increased charges in that implementation. See
[settled batch charges](#settled-batch-charges) for the current comparison.

The 16-spacecraft audits gained **39.85× and 42.45×**. Across all path
work the gains were **14.54× and 20.39×**. At 64 the corresponding audit
gains were 42.34× and 27.35×, with aggregate gains of 15.75× and 11.46×.
These include the scalar coverage shortcut and runner changes. Comparing
the native and control rows isolates the gain from changing the batch
engine. Long holds account for most of the reduction. Moving checks and
multi-phase grids dominate the remaining path work. Discovery, resource
replay, ordering and overlap limit the end-to-end improvement to 12–33%.

On M64 the native run took 44 seconds longer than the matched Elixir
control despite saving 365 audit path worker-seconds. Speculative
verification rose from 654 to 791 worker-seconds. Faster verification
of individual winners does not ensure a shorter coordinator wait.

The timer comparison changed wall time by −1.4%, +4.6%, +0.8% and −5.2%
in table order. These are single runs with different speculative work
and some concurrent development and compilation during the baseline.
They measure observed variation with instrumentation enabled. They
cannot resolve the cost of the timers alone.

For the I16 native run, disabling moving proofs gave 21.17 path
worker-seconds versus 20.58 enabled, with wall times of 129.14 and
129.71 seconds. All digests and asset records matched. The 631,681 skips
count only limb decisions. State generation and other checks still run.
There is no demonstrated wall-time gain from this option alone.

The packed trajectory, moving index and anchors together can exceed
the VM's default threshold for collecting off-heap binaries. On the
I16 day a worker retained about 124,000 words against a 46,422-word
threshold. Repeated full collections during resource replay took the
packed build to 349 seconds. A temporary 2 MiB minimum threshold for
these workers reduced this to 130 seconds with identical results.
The worker restores its prior setting on exit.

### Kernel measurements and limits

Run `MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_path_kernel.exs`
from the same directory. With states supplied at every tick, the limb
and blocked-optics pair measured 1.76 million scalar and 79.47 million
native decisions per second (45.05×). With 30-second anchors and 512
quarter-second ticks, median, p99 and maximum call times were 65.8,
86.0 and 103.2 microseconds in the isolated benchmark.

The differential corpus included 12,000 J2 positions, near-parallel
and antiparallel axes, grazing sight lines straddling each inclusive
limit, inside and near-surface states, and blocked and unknown optics.
Positions matched exactly. The largest measured absolute difference in
either angular margin was zero degrees on this host. The replay floors
of 1e−10 degrees and 1e−8 km are empirical. They do not relax a threshold
or guarantee identical transcendental functions on another platform.
No ambiguous first flag triggered replay across 148,301,829 native
interior ticks in the four measured fleet days.

A separate I16 run timed 28,275 full 512-tick calls from Elixir. Median,
p99 and maximum elapsed times were 69.3, 94.3 and 6,349.9 microseconds.
Ten exceeded one millisecond. A paired timing build measured monotonic
time inside the Rust function through result construction and outside
the call in the same run. Across 28,275 calls, Rust took 68.9, 78.5 and
628.2 microseconds respectively, with none over one millisecond. The
caller observed 69.1, 93.0 and 4,483.3 microseconds, with seven over
one millisecond. The measured kernel stayed within the
[normal scheduler guideline](https://www.erlang.org/doc/apps/erts/erl_nif.html#long-running-nifs).
Caller latency includes scheduling and VM work and has no such bound.
The standard and two timing builds of I16 finished in 129.71, 127.51
and 129.86 seconds respectively, with identical digests and asset records.

## Continuous Earth and Moon clearance over slews

The [limb solver](attitude_planning.md#moving-limb-certificates) uses the
same spacecraft position cells as the earlier moving check. It can now
refute a phase between samples. A supported subspan removes a rule
evaluation while the reflected beam still needs the epoch.

### Where the fleet spends time

On the four Moon-free days below, the earlier verifier already skipped
88–90% of requested moving limb decisions. The limb was nevertheless the
most frequent reason for a path rejection. Each row counts the first
limiting rule per failed path attempt, including early route screens.
The incoming column includes the cruise subset. No outgoing path attempt
was limited by the limb.

| Fleet | Attempts | Path failures | Incoming limb | Of which cruise screens | Activity limb | Terminal limb | Other path failures |
|---|---:|---:|---:|---:|---:|---:|---:|
| Illumination 16 | 3,169 | 2,277 | 2,138 | 2,019 | 28 | 107 | 4 |
| Mixed 16 | 1,969 | 1,273 | 1,175 | 1,088 | 12 | 16 | 70 |
| Illumination 64 | 1,219 | 886 | 843 | 779 | 18 | 22 | 3 |
| Mixed 64 | 674 | 371 | 343 | 312 | 6 | 7 | 15 |

For attribution, replay the non-hold sections of the first 128 booked
transitions and every terminal motion from each saved plan, with the
original phase clocks and modes. The measurements below used timers
around the attitude query, state query and each rule dispatch, including
cache hits. These are separate runs from the full-day timing comparison.
The sample includes settle sections, and successful published plans
exclude rejected proposals.

| Fleet | Sections | Ticks | Attitude ms | State ms | Earth limb ms | Sun ms | Beam ms |
|---|---:|---:|---:|---:|---:|---:|---:|
| Illumination 16 | 926 | 50,167 | 146 | 212 | 55 | 57 | 489 |
| Mixed 64 | 1,373 | 105,339 | 304 | 523 | 110 | 126 | 1,034 |

In the illumination replay, the earlier limb check covered 608 sections
fully and 90 partly. Of the rest, 182 were stationary and 46 had no
supported span. Mixed had 939 full, 94 partial, 281 stationary and 59
other uncovered sections. The Sun proof supported 844 and 1,295
sections respectively. The remaining 82 and 78 were inconclusive.
All sections passed replay.

### Moon-enabled replay

The illumination slice added a +X axis limit of at least 10° from the
lunar limb, using the checked-in DE440s excerpt in EME2000. With only
Moon proofs toggled, all 926 section verdicts, first issues and continuous
phase statuses had the same digest. No lunar rule limited this slice.
Of 50,167 Moon requests, 42,213 used certificates and 7,954 retained
scalar dispatch, including cache hits. Moving path time was 1.482 s
with sampled Moon and 1.217 s with bounds in one paired run. These
measurements concern the saved motions, without replanning.

The remaining requests comprised 5,556 section endpoints, 1,456
stationary interior ticks, 929 ticks on phases where the fixed-axis
extrema check declined coverage and 13 ticks in supported spans shorter
than the finest step. No requests remained due to SPK boundaries or
grazing geometry in this slice.

A single-scheduler production microbenchmark measured 1.23 µs per
UTC lunar enclosure, 5.43 µs per Earth sweep and 6.60 µs per lunar
sweep including enclosure. Each is the median of seven sets of
10,000 calls. The 7.5 s span starts at UTC second 820500000, with a
32 km ball centred at (7000, 28, 0) km and a +X axis rotating from
identity about +Z at 2°/s. Both rules cleared 10° in one cell.

### Matched fleet days

The 24-hour runs used an M1 Pro, OTP 29, Elixir 1.20.4, four workers,
2,000 twilight sites and 40 seconds of demand per active site. All sites
were active at 16 spacecraft and 250 at 64. Run
`packages/orbital_bench/dev/timed_refined_fleet.py` with 30 s anchors and
coarse scans, time blocks, certified interiors, partitioned publication
and native preparation, illumination and path libraries. At 64 add
`--reduced-demand`. Both builds used moving proofs. Moving time sums
the verification and horizon moving stages in worker-seconds. Each tick
requests one Earth check. The last two columns count rule phases.

| Fleet | Bookings | Wall s before → after | Moving s before → after | Ticks | Skips before → after | Fully supported | Refuted |
|---|---:|---:|---:|---:|---:|---:|---:|
| Illumination 16 | 706 | 625.5 → 637.4 | 25.33 → 25.72 | 945,275 | 836,409 → 835,306 | 9,217 | 101 |
| Mixed 16 | 480 | 813.2 → 808.7 | 19.10 → 19.13 | 708,105 | 632,973 → 632,928 | 6,895 | 11 |
| Illumination 64 | 295 | 1,124.8 → 1,126.4 | 16.81 → 17.35 | 480,515 | 426,053 → 425,892 | 4,841 | 20 |
| Mixed 64 | 287 | 1,503.4 → 1,524.0 | 17.52 → 18.50 | 526,375 | 473,045 → 472,977 | 4,997 | 7 |

The solver can stop subdividing a cell once a violation is certain,
so it sometimes skips fewer individual decisions. Refutations include
failed proposals before the sampled witness takes precedence. None
added a new veto in these reports. Reconstructed reports, science,
schedules, physical digests, selection decisions and all 160 horizon and
resource records matched. Credited service stayed at 14,120, 9,600,
5,900 and 5,740 seconds respectively.

Moving time increased by 0.03–0.98 worker-seconds in the single full-day
pairs. A repeated illumination-16 control measured 24.50 s and 641.4 s
wall time. The comparison does not establish a fleet speedup.

To investigate the largest increase, the mixed-64 replay above ran on
one scheduler in reverse order and then forward order. After one warm-up
per build, the medians of three passes were 2.858 and 2.879 s before,
2.993 and 2.992 s after. The first passes took 2.86–2.91 s across all
four runs. With identical ticks, charges and skips, a separate replay
measured about 0.5% more BEAM reductions and 0.2% more words reclaimed
per warm pass. Setting only the replay process minimum heap to 250,000
words reversed the timing difference (3.112 → 2.844 s). These timings
are sensitive to heap sizing. The fleet runs used default heap settings.

## Native illumination discovery

For the 24-hour twilight workload with 2,000 sites, four workers processed
an illumination spacecraft-day in **0.212 s** at 64 spacecraft. A two-minute
probe of the 6,000-member manifest gave **0.210 s** after startup. Mixed
took 0.159 s and 0.162 s respectively. These are discovery times. The
planner still has to route bookings and verify the resulting activities.

### Search and coverage

The native screen reads the Earth-fixed site position and normal from each
packed row. Its horizon test uses the same height-dependent projection as
the [site index](#indexing-fixed-sites-during-refined-discovery). Interior
proofs remain tied to the request and its packed geometry and optics.

A one-second replay of a full day for two spacecraft per design used
co-located sites at −0.5, 0, 0.3, 2, 5 and 9 km. Both screens retained all
93,855 positive-elevation samples and the visible sides of 293 crossings
refined by bisection. All 11,455 direct checks in 87 certified intervals
passed the illumination model.

To measure elevated demand, pass `--synthetic-heights` to
`benchmark_verified_fleet.exs`. It assigns each twilight target a deterministic
ellipsoidal height from −0.5 to 9 km, weighted toward low terrain. Both
parts of a window split at midnight use the same site height. With 16
spacecraft, 2,000 sites, four workers and `--discovery-only`, both search
backends produced identical retained rows and evaluation counts for each
design. The reference run uses `--search-backend reference` with the same
screening. Times below are single runs on the development host.

| Design | Native search | Reference search | Native pairs | Native-run reference retries |
| --- | ---: | ---: | ---: | ---: |
| Illumination | 2.175 s | 30.485 s | 13,977 | 0 |
| Mixed | 1.431 s | 15.302 s | 9,546 | 0 |

Compact, coarse indexed summary discovery can run a batch of illumination
searches after admission. The optional illumination library uses ABI 9.
The reference adapter builds one [astro trajectory](numerical_batch_interface.md#trajectory-handle) per spacecraft on the
discovery worker. The anchor stream has 56-byte rows of seven native-endian
doubles, UTC seconds since J2000 followed by inertial position in km and
velocity in km/s. Sampling uses the latest anchor at or before the query
and the same zonal step or cubic as path verification. The source also holds
prepared Sun positions, observed Bulletin B interpolation data, a constant
UTC offset, the
celestial pole table and the frame bias. Only position transformations are
needed. Length of day affects the velocity transformation.

For the 30-second anchor and coarse cadence, the worker builds rotating
horizon balls and finer enclosures in chunks of 128 anchor intervals.
Visibility covers the entire day so candidate selection and grid charges
do not depend on the certificate optimization. Interior proofs use whole
cells overlapping a request extended on both sides by at least 30 seconds
plus tracking lookback. Adjacent runs merge across chunk boundaries. A
proof without prior history starts no earlier than anchor plus lookback.
Other meshes can use the Elixir enclosure builder and time-bucketed site
trees. The native screen requires one anchor interval per coarse block,
a step of 15 to 60 seconds and at most 4,096 eligible requests. Unsupported
geometry or an unresolved enclosure sends the screen to the reference builder.

A multi-request dirty CPU call handles up to eight requests and 4,096
new complete observations. If that allowance runs out, the worker retries
each affected request independently in Rust. Each independent block can
use the policy budget up to 100,000 charges. The worker preserves the original grid origin,
touching edge cells, block grouping, root brackets and bisection stopping
order. It tests midpoints, removes unknown spans with the same time guards
and checks trimmed endpoints in a fresh evaluation context. Cached states
are shared across the batch. Source and function charges remain local to
each search group. Elixir builds detailed evidence for accepted windows
from the returned limiting constraints, brackets and endpoint rows.

Use `search_backend: :reference` for the Elixir search and enclosure
control with the same point kernel. Full evidence, unsupported sources,
non-surface requests and other models keep the reference search. A pair
that encounters an evaluation or iteration limit, insufficient epoch
precision, unsupported source coverage or an input size limit restarts in the
reference runner with its original budget. No partial result is used.
The Elixir runner checks coverage, model support and visibility exclusion
before using any batch result. Series with a changing TAI−UTC offset,
missing position data or an unsupported interpolation policy stay with
the reference sampler. Neither backend establishes continuous coverage
between samples.

### Isolated partitioned discovery

Use the [verified fleet command](#reproduction) with both release libraries
loaded and append `--discovery-only`. This uses the global partitioned
driver from the fleet-day probes with the same demand, screening, worker
credits and path controls as the bounded planner. Collection stops after
the final partition append, before scheduling. Use `--search-backend reference`
to run the control. Change `--assets` to 64 or 6000 and `--design` to
`mixed` as needed. For the large probes add `--probe-seconds 120`.
The probe stops at the first completed member after the deadline. This
workload fits one admitted batch per spacecraft.

The host and settings match the sampled path measurements above. Before
uses the production search at `7e2afb851` with the isolated timer and
deterministic retained-row hash added. Setup is time to first grant,
including the first screen. Busy and admission estimates are worker
seconds per spacecraft. Admission is included in busy. Return measures
result handling and write measures partition append, both in aggregate
seconds. Collection wall includes startup and hashing. Peak RSS covers
the whole VM. Timers overlap.

| Case | Search | Setup s | Busy s/member | Admission s/member | Return s | Write s | Wall s | Wall s/member | RSS MiB |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| I16 | Before | 0.908 | 3.856 | 0.092 | 0.040 | 0.294 | 18.783 | 1.174 | 446 |
| I16 | Native | 0.467 | 0.518 | 0.093 | 0.025 | 0.299 | 3.851 | 0.241 | 366 |
| M16 | Before | 0.837 | 2.052 | 0.047 | 0.021 | 0.154 | 13.396 | 0.837 | 395 |
| M16 | Native | 0.421 | 0.306 | 0.048 | 0.013 | 0.153 | 2.935 | 0.183 | 349 |
| I64 | Before | 0.925 | 3.711 | 0.097 | 0.158 | 1.143 | 70.665 | 1.104 | 504 |
| I64 | Native | 0.518 | 0.497 | 0.081 | 0.099 | 1.149 | 13.556 | 0.212 | 439 |
| M64 | Before | 0.863 | 1.662 | 0.034 | 0.067 | 0.470 | 49.951 | 0.780 | 407 |
| M64 | Native | 0.458 | 0.241 | 0.029 | 0.042 | 0.471 | 10.160 | 0.159 | 397 |

All four retained-row hashes, evaluation totals and fine-scan durations
matched. I64 charged 57,022,152 evaluations over 2,043,400 fine-scan seconds.
M64 charged 20,367,560 over 716,684 seconds. The four complete runs used
13,992, 9,566, 56,388 and 29,211 native pair results respectively, with
zero reference retries. Compressed partition lengths differed by at most
three bytes. The hash covers the retained rows before compression.
After moving batch decoding behind the common coverage and exclusion
checks, a repeat took 4.114 s at I16 and 15.513 s at I64 (0.242 s/member
at I64). Both hashes and charge totals matched again with zero retries.

The [complete fleet days](#complete-fleet-days-at-6000-spacecraft) include every discovery partition and the final replay.

### Bounded planning and replay

Omit `--discovery-only` for the full planner. The before measurements
come from the native path runs at `8894bea20` (`native-i16.out`,
`native-m16.out`, `native-i64.out`, `native-m64.out`). Only documentation
and a path test changed between that revision and the discovery baseline.
The inputs, four-worker envelope, two prefetched batches per worker,
192 MiB retained limit, eight repairs and native path settings match.

| Case | Before wall s | Native wall s | Bookings | Credited s | Peak uncommitted / limit |
|---|---:|---:|---:|---:|---:|
| I16 | 129.71 | 122.62 | 186 | 3,720 | 8 / 8 |
| M16 | 165.10 | 159.98 | 161 | 3,220 | 8 / 8 |
| I64 | 405.79 | 391.63 | 664 | 13,280 | 8 / 8 |
| M64 | 659.18 | 638.86 | 1,168 | 23,360 | 8 / 8 |

Schedule, physical and science SHA-256 digests matched for every case.
The coordinator may consume the final result from the first worker
while a later worker is preparing its plan. Reservations and results stay
in manifest order. The number of speculative replay evaluations can vary
with timing. The peak and limit were identical before and after. Discovery
overlaps planning, so isolated time savings do not add directly to the
end-to-end speedup. These are single observations on a shared host.

### Where discovery time goes

Separate instrumented runs measured worker seconds per spacecraft. I-prefix
uses the first 64 completed members of the 6,000-member manifest. Bounds
include source preparation and the native screen. Search includes candidate
selection and the native call. Pair processing includes evidence decoding.
Append runs on the coordinator. Nested times are included in their parents.

| Case | Busy | Bounds | Admission | Search | Of which native call | Pair processing | Of which decode | Append |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| I64 | 0.516 | 0.080 | 0.082 | 0.192 | 0.106 | 0.125 | 0.032 | 0.020 |
| M64 | 0.249 | 0.071 | 0.029 | 0.072 | 0.040 | 0.056 | 0.012 | 0.008 |
| I-prefix | 0.600 | 0.171 | 0.083 | 0.192 | 0.104 | 0.124 | 0.031 | 0.021 |

Preparing each trajectory took about 0.10 s on the coordinator and
overlapped the workers. The larger manifest also reconstructs anchors
from checkpoints during worker preparation. The screen itself took
0.052 s at I64 and 0.051 s on the prefix. Candidate and admission work
remains significant even when the native search returns few windows.

In the isolated I16 control, bounds used 0.726 worker-seconds per
spacecraft, including 0.455 for interiors. Admission took 0.093.
Pair processing took 3.257, including 2.787 for event search. Within
event search, grid evaluation took 1.178, interval refinement 0.340,
window midpoints 0.778 and audits 0.019. Reconstructing samples took
0.064, composing windows 0.012 and probing endpoints 0.055.

A separate I16 build with timers inside Rust measured 0.120 worker-seconds
per spacecraft in the kernel. Initial grid observations took 0.030,
per-constraint grid lookups and accounting 0.022, bisection 0.017,
midpoint evaluation 0.035, boundary handling and audit 0.003, final
gap composition 0.0001, endpoint handling 0.002 and encoding 0.001.
Within those phases, sampling states took 0.032 and evaluating the optical
model took 0.012. The 1,755 calls had a median measured kernel time of
1.11 ms and a 99th percentile of 2.02 ms. Instrumentation adds overhead.

### Numerical checks and kernel throughput

On the same 13,992 I16 pairs, the isolated Elixir search took 49.216
worker-seconds, or 3,517 µs per pair. The native calls took 1.758
worker-seconds, or 126 µs per pair. Including batch packing and lazy
evidence decoding gave 2.510 worker-seconds, or 179 µs per pair.
With 820,101 complete model observations, including endpoint probes,
these correspond to about 16,700, 467,000 and 327,000 observations per
worker-second respectively. The native calls receive candidate spans
already prepared by the adapter. The Elixir search obtains those spans
itself. Use collection wall for the whole discovery comparison.

The paired check compared accepted windows, rejection reasons, search
status, block counts of observations and failures, source and function
charges, excluded unknown intervals, certified grid gaps and fresh
endpoint charges. All 9,088 reference searches agreed, including 101
unblocked searches with no grid points. In those cases the compact
response omits the empty group and charges zero. Every one of 1,640,202
packed epoch observations, including lookbacks, matched the Elixir J2
position and fixed-frame bytes. An independent 186,403-epoch check
included each integer second of the first day, 100,000 seeded random
epochs and the remaining day and dataset edges. This bit-level result
is specific to the tested arm64 macOS host.

Across I16, M16, I64 and M64 the screen comparison covered 333,440
spacecraft/request combinations, counting the repeated prefixes. It
matched rotating balls, coarse and fine enclosures, full visibility,
night spans, exclusions, candidate intervals, proofs clipped to the request
plus one fine step on either side, and indexed admission charges. Every
screen used the fused implementation on these workloads.

## Batched trajectory preparation

The verified day integrates Earth J2 every second and retains 2,881 anchors
per spacecraft at 30-second spacing. The optional preparation library
shares the Rust RK4 stages with illumination and path verification. It
advances position and velocity in the same order as the Elixir sampler,
including the shortened last interval and the additions to the UTC epoch.
The position-only consumers skip the fourth acceleration.

The parity criterion is identical bytes, including the epoch. In particular,
the two radius powers use the platform math library just as `:math.pow`
does. Replacing them with repeated multiplication can round differently.
The Rust implementation keeps the existing scalar arithmetic and writes
packed rows directly. We did not prototype EXLA because the lowering of
powers would need independent validation and each spacecraft has 86,400
dependent steps. Rust [does not guarantee portable powf accuracy](https://doc.rust-lang.org/std/primitive.f64.html#method.powf).
The comparison here covers arm64 macOS. No tolerance was added to path,
discovery or idle certificates.

Build and run from `packages/orbital_mission_reference`:

```sh
../orbital_astro/native/j2_batch/build
batch=../orbital_astro/native/j2_batch/target/release/liborbital_j2_batch
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_verified_fleet.exs \
  --preparation-only --prepare-nif "$batch" --prepare-backend native \
  --assets 6000 --sites 2000 --design illumination --workers 8
```

Repeat with `--design mixed`. For discovery and planning, add
`--prepare-nif "$batch"` to the [verified fleet command](#reproduction)
and retain four workers. The Elixir control is `--prepare-backend reference`
or `prepare_backend: :reference` in the adapter. It also reconstructs
checkpoints in Elixir. Without a loaded library, or with fractional anchor or
integration steps, the adapter uses the scalar path. The reference control
uses the new packed storage, so reproducing the original encoding requires
the earlier revision.

### Full-day preparation throughput

On an eight-core M1 Pro with 16 GiB, OTP 29 and Elixir 1.20, each run
prepared all 6,000 spacecraft in a fresh production VM with eight schedulers.
The timed call to `ReferenceMission.prepare_anchors!` includes input
validation, propagation, spool writes and returning the assets and tables.
Generating the fleet and its study took another 20.3–20.4 s outside that
call. Peak RSS covers the whole driver. Each timing is a single observation.

| Design | Original wall (s) | Native wall (s) | Native CPU (s) | Peak RSS before / after (MiB) |
| --- | ---: | ---: | ---: | ---: |
| Illumination | 100.82 | 10.13 | 72.93 | 251 / 251 |
| Mixed | 104.85 | 10.17 | 72.91 | 257 / 259 |

The original revision was `ca8891240`. Both runs used a 512 MiB spool.
Each row holds seven native-endian doubles, in the order used by
[illumination discovery](#native-illumination-discovery). The store uses
the actual dense size to choose the encoding. A full day would require
968,016,000 bytes for 6,000 members. Instead the store writes the first
row of each 64-anchor block, with the count derived from the table size.
This takes 15,456,000 bytes, down from 99,288,000 bytes with external
term encoding. At 16 and 64 the dense rows fit. Admission charges the
actual bytes written in either case.

Separate phase samples on illumination spacecraft gave the following
times in ms per spacecraft-day. The original column is the median of 16
single-spacecraft measurements. The native column is the median of five
serial batches of 16, divided by 16. These timings isolate work on a
single core and do not sum to the parallel wall time.

| Operation | Original | Native |
| --- | ---: | ---: |
| Integration and output generation | 87.65 | 9.91 |
| Checkpoint encoding or selection | 0.046 | 0.007 |
| File creation and writes | 0.536 | 0.133 |
| Reading and reconstructing the day's blocks | 89.28 | 12.83 |

Packing the 16 initial states took 2 µs for the batch. Copying out
each independent binary took 16 µs per member. An empty task returning
a representative scenario and table cost 29 µs on the original path.
The new planner keeps one producer alive. The coordinator timings below
include the handoff, validation, file writes and publication.

### Overlap and discovery latency

The eager benchmark uses up to 16 spacecraft per dirty CPU call with an
8 MiB output limit. The planner instead starts one supervised producer
with a singleton, then advances up to four members per chunk, within
the same byte limit. One-second output reduces the chunk to one member.
A supervised task handles each slot's validation and writes on a fresh
heap. The coordinator waits for the task and publishes its table in order.
A failed batch falls back to scalar preparation in slot order. The producer cannot charge a later slot or leave files
behind after cancellation.

The coordinator keeps the current member's full rows available to the
discovery worker until it projects the shard. Later replay uses the
stored table. This avoids retaining the complete fleet in memory.
The isolated 12.83 ms reconstruction cost was about 2.3–2.5% of
illumination worker time per member and 4.8–5.3% for mixed. Both
exceed the 2% threshold for keeping the direct handoff. In the initial
two-minute probes, reconstructing from seeds on the worker took 550 and
269 worker-ms per completed member for illumination and mixed. Handing
off the rows took 511 and 241 respectively. These are summed busy times
divided by completions. The probes covered different prefix lengths, so
the differences include variation in demand and host load.

The [complete fleet days](#complete-fleet-days-at-6000-spacecraft) include coordinator waits for rows and ordered writes.
Preparation on the producer overlaps discovery.

### Planner progress and result checks

We also measured the first 30 seconds of the 6,000-member bounded
planner after fleet generation. Each pair ran in fresh VMs, reversing
order for the second pair. The table reports the original and native
results in that order, regardless of execution order. RSS covers the
whole driver. Each discovery result consumed by the scheduler represents
one member on this workload.

| Design | First run in pair | First grant (s) | Slowest slot (ms) | Peak RSS (MiB) | Results consumed |
| --- | --- | ---: | ---: | ---: | ---: |
| Illumination | Native | 17.225 / 17.336 | 129.45 / 2.83 | 4,086 / 4,242 | 9 / 9 |
| Illumination | Original | 17.298 / 17.298 | 129.15 / 2.79 | 4,097 / 3,958 | 9 / 9 |
| Mixed | Original | 17.404 / 17.439 | 130.13 / 3.93 | 4,978 / 4,044 | 10 / 10 |
| Mixed | Native | 17.446 / 17.452 | 129.57 / 2.92 | 4,088 / 4,157 | 10 / 10 |

In an earlier version, two major garbage collections on the coordinator
occupied 788 ms of the first 792 ms slot in an illumination trace.
Isolating slot preparation on supervised task heaps brought the slowest
slot below 4 ms. Mean first grant was 56 ms later for illumination and
20 ms later for mixed, within the 73 ms and 42 ms spreads of the original
runs. The RSS difference changed sign with run order. These probes show
no clear whole-planner startup gain and stop before final audit.

For the complete prefix runs, both versions used the same four-worker
bounded planner and release illumination and path kernels. Isolated discovery
preserved the retained-row SHA-256, evaluation counts and fine-scan seconds
on all four prefixes.

| Design | Discovery before / after (s) | Planner before / after (s) | Bookings |
| --- | ---: | ---: | ---: |
| Illumination 16 | 4.05 / 2.91 | 122.81 / 122.11 | 186 |
| Mixed 16 | 2.83 / 2.11 | 159.02 / 167.50 | 161 |
| Illumination 64 | 15.68 / 9.52 | 389.27 / 389.83 | 664 |
| Mixed 64 | 10.46 / 5.77 | 646.55 / 652.05 | 1,168 |

All non-timing planner outputs matched, including every spacecraft record
and the schedule, physical and science digests. The planner overlaps
discovery with verification. Total planner time changed by less than 1% in three
cases. Mixed 16 took 5.3% longer in this single comparison.

The release integration tests compare every stored row, dense and replayed,
for 17 members of each design spread across the 6,000-member fleet, plus
shortened final steps at fractional epochs. The comparison includes
portable tables and the last partial checkpoint block. From the repository
root run:

```sh
tools/test --jobs 1 --only-changed orbital_mission_reference -- \
  test/orbital/mission_reference/trajectory_batch_test.exs --include integration
```

## Settled batch charges

On mixed-64 the native kernel now finishes in **504.0 s** against
**534.6 s** for the matched Elixir control. Native path charges are
**2.4%** above scalar on that day and 0.6–1.8% above scalar on the other
three. This comparison supersedes the earlier bulk reservation results.

The two changes address different costs. A bounded grid cache avoids
repeating supported decisions. Separately, workers stop obsolete proposals
between trials. Before these changes, mixed-64 native and control charged
almost the same path work, far below either two-billion limit. The slower
native run spent 165 additional worker-seconds verifying stale proposals.
Faster audits changed which proposals ran against outdated balances.

### Attribution

Millions of path decisions, native minus scalar on the starting build.
Lost hits compare identical audit sample counts. The audit delta includes
phase checks. Stale counts cover sampled levels in discarded attempts.
The remainder includes committed proposal differences and charges outside
sampled levels. The last two columns show physical skips on the final
native build, separated into partial grid hits and whole repeated levels.
The distinction measures coverage, not the identity of every earlier
scalar cache entry.

| Case | Excess | Lost audit hits | Audit delta | Stale delta | Remainder | Partial skips | Whole levels |
|---|---:|---:|---:|---:|---:|---:|---:|
| I16 | 2.156 | 2.056 | 2.056 | 0.064 | 0.036 | 1.149 | 0.752 |
| M16 | 3.217 | 3.162 | 3.162 | 0.089 | −0.034 | 1.638 | 1.096 |
| I64 | 8.774 | 7.953 | 7.954 | 0.666 | 0.154 | 4.703 | 2.717 |
| M64 | 23.468 | 22.909 | 22.911 | 0.568 | −0.010 | 10.492 | 10.180 |

No indexed interval substitutions occurred in these samples. Moving proof
coverage in the audits matched. Bulk charges caused 451, 437, 1,739 and
1,858 audit cache rotations in table order. Their effect on individual
hits is included in lost reuse. Each illumination run flagged four ticks,
with 16 decisions beyond the flags and at most eight duplicate witness
charges. Neither mixed run flagged a chunk. Returning the unused suffix
and paying once for scalar review matter near a tight limit, but explain
almost none of the measured excess.

An intermediate mixed-64 native run reused only nested grids within each
section. It skipped 11.85 million audit decisions and still charged 115.12
million path decisions. Retaining the last supported grid in the asset
partition also covers repeated transitions. The two tuples describing
a range and its key occupy 12 machine words plus referenced values,
the rule ID list and the partition entry. Storage for the range is
independent of tick count. Each decision still advances the insertion
count. See [batch replay](attitude_planning.md#batched-sampled-replay)
for rotation, worker loss and scalar fallback.

### Elapsed time and worker time

Use the [reproduction command](#reproduction) with native discovery and
the [trajectory preparation library](#batched-trajectory-preparation)
via `--prepare-nif ../orbital_astro/native/j2_batch/target/release/liborbital_j2_batch`.
For scalar omit both path options and pass `--moving-limb`. Control uses
`--path-kernel reference`. Each fresh production VM ran one full day on
the eight-core host, with four workers, 2,000 sites and the same limits.
The starting build includes stage counters. Before and scalar rows are
single runs. Final batch rows average two runs per engine, in opposite
orders. Native, control, control, native on mixed-64 took 503.59, 535.91,
533.38 and 504.50 seconds respectively.

All times are seconds. Preparation, discovery with setup and coordinator
time overlap. Committed verification, independent audits and stale
verification are worker-seconds. The final two columns are subsets of
stale and committed verification spent on early retries.

| Case and build | Wall | Prep | Discovery | Coordinator | Committed | Audit | Stale | Early stale | Early committed |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| I16 before scalar | 163.8 | 0.0 | 2.2 | 161.3 | 91.0 | 311.7 | 168.2 | 43.3 | 0.0 |
| I16 before control | 135.0 | 0.0 | 2.3 | 132.6 | 85.6 | 171.0 | 164.9 | 20.7 | 0.0 |
| I16 before native | 120.8 | 0.0 | 2.2 | 118.3 | 83.3 | 77.3 | 165.5 | 20.2 | 0.0 |
| I16 after scalar | 128.8 | 0.0 | 2.3 | 126.3 | 83.7 | 275.1 | 69.4 | 23.6 | 0.0 |
| I16 after control | 112.9 | 0.0 | 2.3 | 110.4 | 83.3 | 165.6 | 73.6 | 27.7 | 0.0 |
| I16 after native | 98.2 | 0.0 | 2.3 | 95.7 | 81.0 | 74.6 | 76.4 | 31.9 | 0.0 |
| M16 before scalar | 201.5 | 0.0 | 1.7 | 199.6 | 85.7 | 280.6 | 133.4 | 2.3 | 0.0 |
| M16 before control | 177.8 | 0.0 | 1.7 | 175.9 | 85.1 | 166.9 | 133.3 | 2.4 | 0.0 |
| M16 before native | 161.2 | 0.0 | 1.7 | 159.3 | 77.0 | 78.9 | 141.5 | 2.6 | 0.0 |
| M16 after scalar | 123.6 | 0.0 | 1.7 | 121.7 | 87.8 | 258.0 | 24.6 | 2.2 | 0.0 |
| M16 after control | 106.9 | 0.0 | 1.7 | 105.0 | 90.4 | 157.4 | 27.5 | 7.2 | 7.8 |
| M16 after native | 91.3 | 0.0 | 1.7 | 89.4 | 80.4 | 73.9 | 41.4 | 6.8 | 2.2 |
| I64 before scalar | 518.7 | 0.1 | 7.8 | 510.7 | 263.0 | 1159.6 | 396.0 | 68.4 | 0.0 |
| I64 before control | 401.2 | 0.2 | 7.6 | 393.4 | 246.8 | 678.0 | 403.7 | 32.3 | 0.0 |
| I64 before native | 393.1 | 0.2 | 7.6 | 385.4 | 245.8 | 316.9 | 513.6 | 166.2 | 0.0 |
| I64 after scalar | 417.9 | 0.1 | 7.8 | 409.9 | 258.0 | 1080.7 | 216.0 | 50.1 | 0.0 |
| I64 after control | 331.7 | 0.2 | 7.6 | 323.9 | 246.2 | 647.1 | 203.6 | 46.6 | 0.0 |
| I64 after native | 286.2 | 0.2 | 7.6 | 278.4 | 240.6 | 298.3 | 267.1 | 110.4 | 0.0 |
| M64 before scalar | 707.2 | 0.1 | 4.0 | 702.9 | 471.2 | 1172.5 | 602.3 | 173.6 | 54.2 |
| M64 before control | 608.2 | 0.1 | 3.4 | 604.6 | 443.0 | 704.6 | 640.2 | 206.0 | 53.6 |
| M64 before native | 668.6 | 0.2 | 4.1 | 664.2 | 436.1 | 340.7 | 804.9 | 219.2 | 60.2 |
| M64 after scalar | 598.3 | 0.1 | 4.0 | 594.0 | 585.2 | 1087.0 | 318.7 | 70.7 | 27.7 |
| M64 after control | 534.6 | 0.2 | 3.4 | 531.0 | 550.6 | 628.5 | 386.6 | 112.2 | 35.6 |
| M64 after native | 504.0 | 0.2 | 3.4 | 500.4 | 527.5 | 309.7 | 435.8 | 114.3 | 34.8 |

Mixed-64 native discarded 86 proposals before and 95 on average after,
including 32 stopped between trials. Time blocked behind the head fell
from 627.5 to 473.7 s and idle capacity during those waits fell from
1,024 to 676 worker-seconds. Occupancy rose from 60.4% to 64.7%.
Control discarded 70 then 80.5, including 30.5 stopped early. Head
blocking fell from 518.2 to 474.9 s and occupancy was 74.7% then 74.6%.
More attempts can finish with less wasted work. A trial giving audits
priority over later proposals slowed the control to 768 s, and one more
speculative retry left native slower at 632 versus 575 s. Both policies
were dropped. The attempt bound and winner audit order remain unchanged.

### Replay decisions

Millions of decisions. Path comprises committed proposal levels, audit
route and horizon levels, stale proposal levels and the remaining path
charges outside these levels. All includes the other replay kinds.
Proposals can reuse completed trials, so their totals depend on dispatch
order even for winners.

| Case and build | Path | Committed | Audit route | Audit horizon | Stale | Other path | All |
|---|---:|---:|---:|---:|---:|---:|---:|
| I16 before scalar | 28.817 | 0.276 | 22.292 | 5.807 | 0.422 | 0.020 | 45.128 |
| I16 before control | 30.958 | 0.311 | 24.239 | 5.917 | 0.472 | 0.020 | 47.294 |
| I16 before native | 30.973 | 0.311 | 24.239 | 5.917 | 0.486 | 0.020 | 47.343 |
| I16 after scalar | 28.791 | 0.278 | 22.292 | 5.807 | 0.395 | 0.019 | 40.202 |
| I16 after control | 28.951 | 0.280 | 22.427 | 5.822 | 0.403 | 0.019 | 40.558 |
| I16 after native | 28.960 | 0.281 | 22.427 | 5.822 | 0.410 | 0.019 | 40.804 |
| M16 before scalar | 26.197 | 0.185 | 20.422 | 5.395 | 0.183 | 0.013 | 41.815 |
| M16 before control | 29.409 | 0.207 | 23.489 | 5.490 | 0.210 | 0.013 | 45.053 |
| M16 before native | 29.414 | 0.149 | 23.489 | 5.490 | 0.272 | 0.015 | 45.088 |
| M16 after scalar | 26.112 | 0.196 | 20.422 | 5.395 | 0.089 | 0.010 | 35.774 |
| M16 after control | 26.563 | 0.197 | 20.851 | 5.385 | 0.119 | 0.011 | 36.481 |
| M16 after native | 26.584 | 0.178 | 20.851 | 5.385 | 0.159 | 0.012 | 36.803 |
| I64 before scalar | 110.383 | 0.933 | 84.000 | 24.197 | 1.190 | 0.063 | 157.776 |
| I64 before control | 118.642 | 1.083 | 91.608 | 24.543 | 1.344 | 0.065 | 166.042 |
| I64 before native | 119.157 | 1.072 | 91.608 | 24.543 | 1.856 | 0.078 | 171.684 |
| I64 after scalar | 110.197 | 0.959 | 84.000 | 24.197 | 0.986 | 0.055 | 148.659 |
| I64 after control | 110.702 | 0.950 | 84.515 | 24.195 | 0.983 | 0.059 | 148.026 |
| I64 after native | 111.067 | 0.931 | 84.515 | 24.195 | 1.356 | 0.070 | 151.624 |
| M64 before scalar | 103.562 | 1.337 | 81.482 | 19.212 | 1.453 | 0.078 | 172.020 |
| M64 before control | 126.778 | 1.403 | 104.097 | 19.508 | 1.685 | 0.084 | 196.518 |
| M64 before native | 127.031 | 1.312 | 104.097 | 19.508 | 2.021 | 0.093 | 203.623 |
| M64 after scalar | 103.458 | 1.507 | 81.482 | 19.212 | 1.185 | 0.072 | 164.391 |
| M64 after control | 105.822 | 1.461 | 83.766 | 19.081 | 1.434 | 0.080 | 169.038 |
| M64 after native | 105.962 | 1.394 | 83.766 | 19.081 | 1.633 | 0.088 | 170.797 |

Across all 32 runs, the schedule, science and physical digests, complete
spacecraft rows, credited seconds and audit sample counts matched within
each case. Bookings were 186, 161, 664 and 1,168 respectively.

The isolated `benchmark_path_kernel.exs` measured 10,000 calls of 512
ticks with RK4. Median and p99 were 66.46 and 86.58 µs before, 67.58
and 81.13 µs after, and 50.67 and 58.00 µs with every fourth tick reused.
The production call now returns two integers instead of 21,504 bytes of
row data. The diagnostic call still exposes positions and margins using
the same math. The current platform library exposes this scan through ABI 11. In a separate local
worker loop, seven runs of one million scalar path charges with both
limits enabled took a median 305 ms before and 118 ms after replacing
local ETS increments with bounded atomic compare-and-exchange.

## Per-asset trajectory measurements

See [trajectory providers](../../../orbital_astro/docs/numerical_propagation.md#trajectory-providers)
for the asset fields, input limits and interpretation of the residuals.
From `packages/orbital_dynamics` run
`mix run ../orbital_bench/dev/benchmark_trajectory_providers.exs`.
These local measurements use 30 s anchors. Preparation includes source
evaluation, quarter-interval checks, packing and hashing. Times are medians
of five warm calls on an eight-core ARM laptop under concurrent load.

| Source | Span | ms | Max position residual (m) | Max velocity residual (m/s) |
| --- | ---: | ---: | ---: | ---: |
| DOP853 J2 and exponential drag | 1 day | 77.0 | 0.02685 | 0.002685 |
| DOP853 J2, Sun and Moon | 1 day | 61.2 | 0.00000253 | 0.000000252 |
| SGP4 with terrestrial reduction | 1 day | 168.0 | 0.06440 | 0.03333 |
| OEM at its supplied spacing | 300 s | 0.155 | 0 | 0 |

A separate DOP853 integration used a 5 s maximum step, relative tolerance
10⁻¹⁴ and absolute tolerances of 10⁻¹⁰ km and 10⁻¹³ km/s. Each comparison
sampled the stored cubic 11 s into every 30 s interval, away from the
certificate epochs. The third-body case uses the DE440 gravitational
parameters for the Sun and Moon.

| Day-long comparison | Samples | Max position difference (m) | Max velocity difference (m/s) |
| --- | ---: | ---: | ---: |
| J2 and exponential drag | 2,880 | 0.02317 | 0.001773 |
| J2, Sun and Moon | 2,880 | 0.00000236 | 0.000000167 |

At day end the 250 km, 250 kg drag case (2 m², coefficient 2.2) was
317.092 km from the J2-only solution. The sight lines differed by
52.3613° at the ground site directly beneath the J2 endpoint. The circular
42,164 km equatorial case, starting at 21° inertial longitude, changed
by 7.35766 km and 0.011760° with the pinned solar and lunar ephemeris.
The control used 5 s J2 RK4 steps. Both endpoints were above the site
horizon in each comparison. These differences include the integrator
change. The original J2 planner already booked both low-threshold GEO
requests on a 250 s horizon. Both models clip continuous visibility to
seconds 1 through 250 after the tracking lookback.

The six-asset, two-site integration test mixes three J2 assets with
SGP4, drag and OEM. With release platform and illumination libraries all
12 pairs returned native results, with zero fallbacks. Scalar search
produced identical opportunities and activities. The native position
microbenchmark measured 84.77 ns for direct J2, 85.86 ns for tagged J2
and 5.47 ns for tagged cubic (median of five 2-million-call loops with
resident rows, excluding bracket lookup).

The four-worker verified day used the admission and flags in “Reproducing
a complete day” with partitioned publication. Every file in each native
report directory matched its J2-only baseline. Schedule, decision, verdict
and physics digests, proposal counts and native batch counts also matched.

| Design | Assets | Opportunities | Bookings | Complete report SHA-256 |
| --- | ---: | ---: | ---: | --- |
| Illumination | 16 | 8,525 | 768 | `21e7b9c48490c5247ab5c0bbc7041ffb1a8bd7964890db43481631ee9b100a4b` |
| Illumination | 64 | 32,657 | 2,560 | `76873fae8af27de878a31e05a28168713b9bae101d5012f3ccfaf7eecd3f526a` |
| Mixed | 16 | 4,221 | 681 | `3da3eb94ee3cfa25bad0c536842537a17a3c5794574cf776e3cb34b8652aaa14` |
| Mixed | 64 | 13,097 | 2,327 | `1990482dd502892ec8b3e21c00c49a8dabe5a52126e758a7f5a0fb28302d754c` |

For each 64-member design the run order was baseline, tagged, tagged,
baseline with one day running at a time. Wall times include VM startup.
The repeat reports were byte-identical. Neither design showed a wall-time
regression in these pairs. With only two runs per build, treat the small
differences as host-specific.

| Design | Baseline (s) | Tagged (s) | Baseline mean (s) | Tagged mean (s) | Change |
| --- | --- | --- | ---: | ---: | ---: |
| Illumination | 268.946, 269.301 | 263.751, 265.596 | 269.124 | 264.674 | −1.65% |
| Mixed | 249.065, 240.782 | 237.273, 240.146 | 244.924 | 238.710 | −2.54% |

For scalar path and resource replay, omit `--platform-nif` and retain
native illumination discovery and J2 preparation. Compare each backend
to its own baseline. The controls agree on schedules, opportunities,
decisions and asset verdicts. The single differing report value between
backends is `attitude_planning.path_constraints.rule_evaluation_count`.
The native moving-limb checks avoid some scalar evaluations, changing
the corresponding digests, including the complete report hash.

| Design | Assets | Native rule evaluations | Scalar rule evaluations | Scalar baseline report SHA-256 |
| --- | ---: | ---: | ---: | --- |
| Illumination | 16 | 15,641,466 | 16,212,249 | `20f47cf793b00af2cec8cecc269a0c3f4bcf7b8603cc0f75191b9073481b1231` |
| Illumination | 64 | 57,561,948 | 59,907,323 | `c29dd2130103a52cd6dc92993034eb427c2061f2a2c76afa6ad707d422947a56` |
| Mixed | 16 | 15,064,518 | 15,819,681 | `b53af7b8709fea8333f3d41dbaaef2375859a08b41edba969bb39ebc2d172182` |
| Mixed | 64 | 54,982,476 | 57,157,257 | `77d13d220bcf75e376bf537d9fe4115f4414d95b5454a1a9c42ec880291e6b04` |
