# orbital_data_storage

`Orbital.DataStorage.budget(assets, policy)` returns a standalone `data_budget.v1` artifact. `replay/1` checks the complete reduction and identity against the retained ledgers. `markdown/1` renders a spacecraft summary. The study and campaign adapters construct the ledgers from the corresponding source artifacts.

Each spacecraft declares its horizon, capacity, initial inventory, contacts, coverage and ledger. An interval row gives a uniform rate in bit/s over a half-open interval. An instant row gives a volume in bits. Generation rows identify their source. Offer rows identify a contact and carry its separate playback cap. Source references identify the activity or saved sample. Campaign volumes use decimal MB at the adapter boundary, with 8,000,000 bits per MB.

The bounded recorder admits simultaneous generation and playback with independent bandwidth caps. At full capacity, incoming data that cannot be admitted is lost. Playback consumes the oldest admitted data first. Simultaneous sources share admitted flow proportionally. Each constant-flow interval splits internally when the recorder first fills or empties. The report retains the inventory peak, contact deliveries, unused capacity, write rejection and remaining inventory.

Latency measures time from generation to the end of downlink transmission. The known-age distribution weights each bit equally. Initial inventory without a generation epoch contributes separately to censored delivered volume and a lower bound on its age integral. Product completion requires every generated bit to reach a contact. Continuous housekeeping sources retain their volume and bit ages and have no product deadline. Light travel, retransmission and ground processing are outside this model.

The optional closure criteria are `max_lost_bit`, `max_backlog_bit`, `max_product_latency_s` and `require_link_derived_capacity`. An empty policy requests accounting alone. A lost product has a negative-infinite deadline margin, serialized as `negative_infinity`. An undelivered product already past its deadline fails using its age at the horizon. Incomplete coverage is explicit and fleet totals cover only supported recorders.

The reducer sweeps ledger edges and retains FIFO lots. Runtime includes sorting events, processing active producers, matching lots with contacts and computing exact quantiles from the piecewise-linear delay distribution. For k matched pieces the quantile calculation takes O(k log k). The required source/contact attribution can grow with both the number of simultaneous sources and the number of contacts.

Run the package tests with `tools/test orbital_data_storage --jobs 1`.

## Portable recorder and activity traces

The [portable recorder](../../crates/orbital_data_storage_recorder/src/lib.rs)
uses binary64 rates and volumes, caller-owned storage and no allocator. See the
[Cargo example](../../examples/data_storage_consumer/src/main.rs) and
[checks and rollback](../../docs/rust.md#portable-recorder). Mix requires Rust
1.91 or later and a host linker to build the recorder adapter.

`Recorder.instant_mb_series/3` takes initial fill, capacity and ordered
`{produced, offered}` pairs in decimal MB. Each returned tuple contains fill,
delivery, overflow and empty service in MB. ResourceStateTrace applies status
and link limits first, then calls once per nonempty spacecraft history.
Even ignored activities round-trip the fill through bits and MB. Integer link
caps multiply by 8,000,000 before packing. Integer bit volumes below 2^53
are exact in binary64. Larger values can round when entering floating-point arithmetic.

## Fleet ledger

Campaign and mission-reference budgets call the [host ledger](../../crates/orbital_data_storage_ledger/src/lib.rs)
once per fleet. OTP validates the source declarations, supplies reduction
order and reconstructs identifiers and evidence. Host Rust shares the recorder
balance and saturation formulas, consumes lots and computes latency for each
asset and the whole fleet. Inputs and intermediate integral operations must fit
signed 128 bits. Wider values raise `ArgumentError`. Large map order and
integer conversion depend on the worker runtime. Use matching builds.
See [verification, costs and rollback](../../docs/rust.md#fifo-budgets).

## Other callers

Mission analysis reserves the read port for required playback and leaves the
state unchanged on unknown rates in its scalar callback. ResourceProjection
still interleaves scalar activity changes with roll-forward and handles missing
capacity separately. Its DataBudget adapter converts MB to bits for the ledger.
