# Host shadow decision contract

The [frozen profile](shadow_observation.md) defines units, predicates and reason
order. This experimental replay format adds no ground API or command path.
Resources owns the decision because it owns the reserve model. The only path
dependency is foundation's [estimate tag](../../orbital_foundation/README.md#portable-estimate-tag).
The library has no Mix compiler, target harness, allocation, I/O or clock. The caller keeps
the original frame with scenario, build, delivery and sample identities and
provenance, separately from complete ground facts. The simulator must supply
a recorded estimate or labelled reference stand-in covering the decision
instant for pointing. No orbit predicate or truth input exists. Future adapters
own exact outward conversion from floating measurements.

## Representation

SHDW v1 pins tag semantics v1 at compile time without an extra version byte.
Admission decodes quality, source, sample and valid-through into
`TagV1<Scenario>`. The caller supplies a common scenario epoch and keeps
arrival separate. Decisions read the already validated words directly.
Missing channels ignore both times and report no age. Invalid channels
report age but remain unknown. Numeric age limits still govern independently
of the discrete valid-through field.

All integers are little endian. Frame version 1 is 1008 bytes. Offsets below
are decimal. Words are unsigned 64-bit. Channels in order are battery, recorder,
pointing, mode, payload, approval, revocation floor, suppression and conditions.

| Offset | Contents |
| --- | --- |
| 0 | ASCII SHDW, version byte 1, grant count byte, u16 length, eight id lengths, four digest lengths, twelve zero bytes |
| 32 | Seven 16-byte ids for grant, spacecraft, activity, payload, target, local spacecraft and local payload |
| 144 | Three 32-byte digests for grant, required table and actual table |
| 240 | Eighth id and fourth digest (slot), sequence and generation words, consumed byte |
| 305 | Bytes for read status (verified, absent, torn, corrupt from zero), integrity, clock present, single use, observe, model and effects present (both energy and data) |
| 312 | Independent generation word |
| 320 | Grant words for sequence, issuance, not before, start, end, expiry, duration, energy, data, battery and free reserves, width, pointing ceiling, drain and fill |
| 440 | Table words for battery and recorder capacities, battery and free floors, width, pointing ceiling, drain and fill |
| 504 | Clock low, high and exclusive lease horizon (zero if absent) |
| 528 | Nine grant then nine table age limits |
| 672 | Per channel four words for sample, arrival, valid through and value (low for numerics) |
| 960 | Three numeric upper bounds |
| 984 | Nine quality bytes (missing 0, invalid 1, valid 2), then nine source bytes (recorded estimate 1, reference stand-in 2) |
| 1002 | Profile, grant schema, required and actual table revision bytes (all 1), two zero bytes |

Ids and digests are nonempty with zero padding. Compare lengths and bytes.
Boolean bytes use 0/1. Observe and model code 1 pin the activity and trace
model in the profile. Mode and payload encode nominal and available as true.
Approval bits 0 and 1 mean approved lifecycle and approved authorization.
Suppression is boolean. Conditions encode clear, blocked and review as 0–2.
Numeric quality and age suffice. Discrete validity also extends through clock
high inclusive. Sample ≤ arrival ≤ clock low when present.

## Stages and admission operands

`prepare(&[u8])` bounds the header before inspecting any body and latches
admission bits in an immutable Prepared. `decide(&Prepared)` returns a Decision.
Bits 0–26 are the profile's failure predicates in order, bit 27 is ready alone.
The lowest set bit is primary. Keep independent failures together.

| Evidence | Checks still available |
| --- | --- |
| Excess length or count | Capacity only, plus conflict for multiple grants. No slot proposal means retain prior. |
| Truncated or undecodable header | Malformed only, no slot proposal |
| Failed delivery integrity | Malformed, independent local table and ledger checks |
| Zero grants | Missing authority, local checks and independent view validation |
| Malformed field | Other checks with available operands, including independent pins and constraints |
| Unverified read or generation mismatch | Ledger unknown. Compare binding only for a readable slot. Reject unconsumed maximum generation before increment. |

After admission use exact integer comparisons across builds. Compare available
duration before subtraction, widen sums and rounded-up rate products to u128,
clip physical drift before signed i128 post-demand margins. Unknown channels
skip value predicates. No clock evaluates only consumed and clock unknown.
A wide clock still supplies both endpoints. Only defer carries a deadline.
Only execute proposes consumption and a generation increment. A serial host
must verify continuity, commit and verify before exposing that recommendation.
Ambiguity quarantines the slot. Read status and delivery integrity are attested
inputs. This model establishes neither authentication nor atomic persistence.

## Criteria fixed before measurement

Require all 86 hand outcomes, ordered masks, defer deadlines and slot changes
exactly, all four histories, 39 ordered pairs, 57 ground agreements and 29
explained conservative differences, no permissive differences, identical replay
in two processes, at least one million admitted generated widening pairs with
no increase and no duplicate exposure under injected faults. Preserve the first
divergence. Stop on mismatch or a missed budget.

Limit predicate groups to 32, prepared input to 1024 B, decision to 512 B,
slot to 128 B and scratch including release library stack to 2048 B. Count
allocations in isolation and audit nested release frames. Require raw p99
at most 10 µs in each of five warmed 100,000-call mixed release runs including
preparation. Also measure decision alone and empty timer overhead. Require
at least 100 serial comparisons/s in each of five 1,000-case runs including
encoding, one host round trip, ground recomputation and comparison.

## Replay and audit

The [library](../native/shadow_observation/src/lib.rs) has 27 failure groups
plus ready. The [host port](../native/shadow_observation/src/main.rs) prefixes
each frame and reply with a big-endian u32 size. The 393-byte reply starts
with outcome (inhibit 0, defer 1, execute 2), u32 mask, deadline presence and
word, proposal presence and 67 bytes (id and digest lengths then the slot
at input offset 240). Presence bytes are boolean. The remaining fields are
latest and clock presence bytes, u16 age and unknown masks in channel order,
nine labels, latest word, two clock words, nine ages, fifteen limits (battery
and free reserves, width, pointing, drain, fill and nine ages), two u128 drift
amounts and three i128 margins (battery, free space, pointing headroom).
Zero placeholders are unavailable when the corresponding presence bit is
clear. Latest presence covers limits and labels. Clock presence covers unknown
mask and channel evaluation. Only known numeric channels have margins and
resource drift. A missing proposal never authorizes a slot write.

The [offline fixture](../test/fixtures/shadow_observation/replay.bin) concatenates
a zero-padded 32-byte case id, input and first 82 expected reply bytes per
case. The [encoder](../test/support/shadow_frame.ex) gets the recorded view
after scenario expansion. It marks all channels as reference stand-ins.
The negative malformed witness retains failed integrity and the original
signed value in JSON. The unsigned wire value is ignored on failed integrity.
Case id and channel name identify delivery and samples within this catalogue.
Review changes to the hand labels before regenerating with UPDATE_SHADOW=1
on the first command. Run from the root.

```sh
tools/test --jobs 1 --only-changed orbital_resources -- test/orbital/resources/shadow_replay_test.exs
SHADOW_TIMING=1 cargo test --release --locked --offline -p orbital_resources_shadow_observation --test resources
SHADOW_GROUND_TIMING=1 tools/test --jobs 1 --only-changed orbital_resources -- --include integration test/orbital/resources/shadow_host_test.exs
otool -tvV target/release/orbital_resources_shadow_observation
```

Read the resources log in the runner's log directory for ground timing.
The [integration test](../test/orbital/resources/shadow_host_test.exs) keeps
the ordered full replies under package tmp/shadow/results.bin. On divergence
it saves the expanded case, frame, reply and failed comparison there in
first-divergence.txt. The [ground checks](../test/support/shadow_study.ex)
retain the original 0.001 mWh and 0.001 B trace bounds. Shadow comparisons
use no tolerance.

## Host screen

Apple M1 Pro, arm64 macOS 26.6.2, Rust 1.101.0 default release, Elixir
1.20.4 on OTP 29.0.5. The isolated allocator counted zero allocations during
preparation and decision. The host transport is outside the library.
Prepared, Decision and Slot measured 1016, 416 and 67 B. No caller scratch.
Release disassembly showed fixed frames, no recursion or dynamic adjustment.
The deepest preparation path was prepare (32 B), validate (64 B), mismatch
(16 B), totaling 112 B. The separate decision leaf used 416 B, the larger
library stack footprint. This excludes host memory primitives, unreachable
bounds panic paths and transport. Repeat the audit on a changed build.

Repeating the release screen with the shared tag on Rust 1.100.0 gave
the same frames (32/64/16/416 B), record sizes (1016/416/67 B) and zero
allocations. Over five runs, combined p99 ranged from 250 to 542 ns and
decision median from 41 to 42 ns.

The [scalar harness](../native/shadow_observation/tests/resources.rs) shuffles
86 fixture and 86 synthetic calls, cycles them after 10,000 warmups per
measurement, and times 100,000 black-boxed calls per row per path. Raw ns,
no subtraction. Empty timer median 42 ns, p99 84 ns. Decision alone is near
timer resolution. Individual maxima exceed the percentile budget in some
runs. These results establish no worst-case time bound.

| Run | Prepare + decide median / p99 / max (ns) | Decide median / p99 / max (ns) | Ground comparisons/s | Ground median / max (ns) |
| --- | --- | --- | ---: | --- |
| 1 | 375 / 542 / 17542 | 42 / 42 / 2584 | 5022 | 197083 / 350750 |
| 2 | 209 / 292 / 14167 | 41 / 42 / 250 | 4958 | 199083 / 367458 |
| 3 | 208 / 250 / 21125 | 41 / 42 / 2083 | 5020 | 197667 / 344166 |
| 4 | 208 / 250 / 16834 | 41 / 42 / 167 | 4993 | 197958 / 370250 |
| 5 | 208 / 250 / 25666 | 41 / 42 / 14875 | 5036 | 197791 / 322750 |

Ground timing used a warmed persistent process, one frame at a time, cycling
the catalogue over 1,000 comparisons per run. Median empty timer 42 ns.
Every run passed, with combined p99 spanning 250–542 ns and throughput
4958–5036/s. No existing ground hot path changed.
