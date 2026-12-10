# orbital_data_storage

`Orbital.DataStorage.budget(assets, policy)` returns a standalone `data_budget.v1` artifact. `replay/1` checks the complete reduction and identity against the retained ledgers. `markdown/1` renders a spacecraft summary. The study and campaign adapters construct the ledgers from the corresponding source artifacts.

Each spacecraft declares its horizon, capacity, initial inventory, contacts, coverage and ledger. An interval row gives a uniform rate in bit/s over a half-open interval. An instant row gives a volume in bits. Generation rows identify their source. Offer rows identify a contact and carry its separate playback cap. Source references identify the activity or saved sample. Campaign volumes use decimal MB at the adapter boundary, with 8,000,000 bits per MB.

The bounded recorder admits simultaneous generation and playback with independent bandwidth caps. At full capacity, incoming data that cannot be admitted is lost. Playback consumes the oldest admitted data first. Simultaneous sources share admitted flow proportionally. Each constant-flow interval splits internally when the recorder first fills or empties. The report retains the inventory peak, contact deliveries, unused capacity, write rejection and remaining inventory.

Latency measures time from generation to the end of downlink transmission. The known-age distribution weights each bit equally. Initial inventory without a generation epoch contributes separately to censored delivered volume and a lower bound on its age integral. Product completion requires every generated bit to reach a contact. Continuous housekeeping sources retain their volume and bit ages and have no product deadline. Light travel, retransmission and ground processing are outside this model.

The optional closure criteria are `max_lost_bit`, `max_backlog_bit`, `max_product_latency_s` and `require_link_derived_capacity`. An empty policy requests accounting alone. A lost product has a negative-infinite deadline margin, serialized as `negative_infinity`. An undelivered product already past its deadline fails using its age at the horizon. Incomplete coverage is explicit and fleet totals cover only supported recorders.

The reducer sweeps ledger edges and retains FIFO lots. Runtime includes sorting events, processing active producers, matching lots with contacts and computing exact quantiles from the piecewise-linear delay distribution. For k matched pieces the quantile calculation takes O(k log k). The required source/contact attribution can grow with both the number of simultaneous sources and the number of contacts.

Run the package tests with `tools/test orbital_data_storage --jobs 1`.
