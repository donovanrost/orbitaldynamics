# Serialized shadow restart

The [portable protocol](../../../crates/orbital_resources_shadow_observation/src/continuity.rs)
adds simulated continuity around the unchanged [SHDW v2 evaluator](shadow_decision_contract.md).
The [downstream example](../../../examples/shadow_continuity_consumer/README.md)
owns simulated storage and fault injection. The host port and bench still
evaluate proposals only. Ground retains authorization, worker placement,
persistence, retry and evidence. No result grants permission, changes actual
resource state or causes a command. A prior service requires independent
confirmation. Score containment separately through the end of collection.

## One session per provisioned grant

1. Supply a trusted original unconsumed 67-byte image, a fresh storage read,
   independent generation high water and the retained maximum admitted clock
   high in scenario nanoseconds (initially zero). The example checks checkpoint
   version 1 separately from SHDW v2. Restart accepts the exact initial image
   or the same binding with consumed set and generation incremented once.
   High water must match. Reject any other version, ambiguous read, foreign
   binding, inconsistent consumption or generation. Never provision on failure.
2. Assemble local ledger fields before submission. Supply the unmodified frame,
   read and high water to `assess`. Framing rejection keeps the original mask.
   Once the header is readable, mismatched evidence closes the session.
   Matching bad reads retain the ordered admission failures and close it too.
   A completed inhibit or defer carries the original decision. Preserve the
   current clock floor even on non-execution. Missing time inhibits. A lower
   admitted high endpoint withholds without changing the floor or closing
   the session. This protocol refusal has no SHDW bit. Equality is allowed.
3. For a pending proposal, retain its floor first. Write its exact slot,
   advance the independent high water, read both back and call `verify`.
   A verified exact image and the checked successor generation release one
   advisory decision. All other readbacks withhold with ledger_unknown (32).
   A failed write returning the original unconsumed image must never expose
   a fresh decision. The session closes before lending the pending token,
   so dropping or forgetting it cannot reopen the session.
4. On a crash discard volatile state. Before either write, a trusted restart
   permits fresh assessment. Between writes, either half state fails closed.
   After both, restart observes consumption even if release was lost. A
   verified restart can clear volatile quarantine. Reconnection alone cannot.
   Replay the original inputs and compare the released log independently.
   Never infer an effect from a grant or a release.

Only the original unconsumed image can yield a pending transition. An exact
successor readback keeps the binding and changes only generation and consumed.
At the same assessment instant this gives the same consumed-only inhibit as
a second evaluation. A successful release therefore leaves every permitted
restart consumed, and a rollback of the slot alone fails the high-water check.
An expired assessment raises the clock floor to at least expiry. Later admitted
times either fail the floor check or still fail expiry. The same argument
applies past latest start. A defer carries no permission forward. A fresh
lease can restore coverage within the unchanged grant.

## Caller assumptions

The caller serializes all attempts, including across restarts, and attests
an immutable grant and parameter binding, delivery integrity, scenario epoch,
clock intervals, lease completeness, storage reads and independent evidence.
It preserves the initial image separately and the clock floor across every
reset. Verification occurs at the same simulated instant as assessment with
no intervening changes to lease, revocation or time. The API cannot detect
joint rollback, a lost floor, fabricated evidence, substitution under a digest,
a forked session or direct use of an evaluator proposal. It provides no
authentication, atomic storage, fault protection or flight qualification.

The [output commitment problem](https://doi.org/10.1145/568522.568525)
motivates withholding until verification. [Memoir](https://www.microsoft.com/en-us/research/publication/memoir-practical-state-continuity-for-protected-modules/)
and [Ariadne](https://www.usenix.org/conference/usenixsecurity16/technical-sessions/presentation/strackx)
discuss rollback protection and crash recovery. This simulation accepts loss
of availability on ambiguity. [NASA SWE-134](https://swehb.nasa.gov/spaces/SWEHBVD/pages/102695493/SWE-134%2B-%2BSafety-Critical%2BSoftware%2BDesign%2BRequirements)
informs the restart prerequisite checks.

## Replay evidence

In the [fixture](../test/fixtures/shadow_observation/histories.txt) each step
records result, reason mask, optional deadline in ns, exact symbolic slot and
independent generation. The runner compares all slot bytes. Before, half and
after cut the attempt before the slot write, between writes and after both.
Ambiguous loses verification. Rollback restores only the original image.
Foreign changes the id, flip sets consumption at the original generation and
clear removes it at the successor generation. Conflict changes the delivered
digest. The [worker test](../test/shadow_continuity_test.exs) runs complete
histories from the same declared input locally and on both peers, reverses
order, swaps placement and explicitly retries after discarding completed output before delivery and
observing worker termination. Repeating a whole scenario is independent of
a simulated restart within it. No exactly-once worker guarantee follows.

The unchanged 100-case catalogue matched direct decisions including proposals,
ordered masks and deadlines. Independent ground checks still gave 66 agreements,
34 conservative differences and no permissive differences. The same million
widening pairs and 10,000 seeded 12-attempt histories passed. The
[continuity tests](../../../crates/orbital_resources_shadow_observation/tests/continuity.rs)
also enumerate 32,768 five-step scripts over clean delivery, three crash cuts,
failed write, expiry, restart and rollback. This is bounded evidence.

## Cost screen

On Apple M1 Pro, Rust 1.100.0 release, run the following from the root.

```sh
SHADOW_TIMING=1 cargo test --release --offline --locked -p orbital_resources_shadow_observation --test resources -- --nocapture
cargo rustc --release --offline --locked -p orbital_resources_shadow_observation --lib -- --emit=asm
cargo rustc --release --offline --locked -p orbital_resources_shadow_observation --lib --target thumbv7em-none-eabihf -- --emit=asm
```

Five mixed runs of 100,000 calls after 10,000 warmups per run gave the
following raw Instant timings in ns. Empty timer median was 0 and p99 was 42.
The full path includes fresh restart and conditional verified readback.

| Path | Median range | p99 range | Largest sample |
| --- | ---: | ---: | ---: |
| Decision only | 42 | 84 | 87,458 |
| Prepare and decide | 208 | 292–333 | 300,167 |
| Full path | 291–292 | 375 | 932,166 |

All runs met the 10 µs p99 screen. Outliers preclude a worst-case claim.
The original serial ground round trip measured 4,484–4,813 comparisons/s
over five runs of 1,000. Separately the example processed 443,467–1,295,376
steps/s including log comparisons across both toolchains and dependency
modes, excluding build and process startup (100 repetitions of 43 steps
per trial). Host throughput depends on cache state and timer resolution.

No allocations were counted in the isolated mixed library calls. Host sizes
in bytes were 16 prepared, 448 decision or release, 67 slot, 80 session,
464 assessment or pending and one withheld. The original frame is caller
input. The protocol does not duplicate it. Release assembly on AArch64
showed 112 bytes for restart, 128 for verification and 992 for assessment
plus 432 for its deepest library callee (decision), 1,424 combined. Count
caller inputs, returned objects, runtime helpers and interrupt space separately.

For `thumbv7em-none-eabihf` the same release build used 104 bytes each
for restart and verification. Assessment used 480 plus 800 for decision,
1,280 bytes combined including saved registers. Both library paths fit
the 2 KiB scratch screen. This is static assembly inspection. Target
linkage, runtime helper stack and hardware latency remain unmeasured.
