# Host shadow decision contract

The [frozen profile](shadow_observation.md) defines units, predicates and reason
order. This experimental replay format adds no ground API or command path.
Resources owns the decision because it owns the reserve model. No path edges,
Mix compiler, target, allocation, I/O or clock in the library. The caller keeps
the original frame with scenario, build, delivery and sample identities and
provenance, separately from complete ground facts. The simulator must supply
a recorded estimate or labelled reference stand-in covering the decision
instant for pointing. No orbit predicate or truth input exists. Future adapters
own exact outward conversion from floating measurements.

## Representation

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
