# Sampled heater and electrical load

Run `tools/check_rust_consumers` from the root for the path build and add
`--git` for a local pinned checkout. The [caller](src/main.rs) uses only
the public host library. Two insulated nodes each have 100 J/K and start
at 280 K. Times are elapsed seconds from the start of the example.

| Interval (s) | Enabled | Heater W | Other heat W | End temperature of first node (K) |
| --- | --- | ---: | ---: | ---: |
| [0,20) | yes | 10 | 0 | 282 |
| [20,30) | no | 0 | 0 | 282 |
| [30,60) | yes | 10 | 0 | 285 |
| [60,70) | yes | 0 | 5 | 285.5 |

Equality at 280 K switches on. The inhibited interval preserves the latch.
Equality at 285 K switches off. The first node gains (500 + 50) / 100 = 5.5 K.
The second stays at 280 K. The ideal electrical store supplies only the
heater and changes by −500/3600 Wh. The split at 30 s resumes with the
latch set. No extra controller sample is inserted.
