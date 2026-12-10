# Synthetic QPSK modem specification

Revision A. This example transmits one QPSK symbol per clock cycle. The two clocks are discrete settings. Net efficiency includes rate-half coding and frame overhead. The receiver threshold is an ideal AWGN reference for the stated packet error probability. Charge both loss allowances separately.

## Table 1

| Parameter | Value | Unit |
|---|---:|---|
| low_clock_hz | 250000 | Hz |
| high_clock_hz | 1000000 | Hz |
| net_bits_per_symbol | 0.95 | 1 |
| roll_off | 0.25 | 1 |
| required_es_n0_db | 2 | dB |
| packet_error_probability | 1e-05 | 1 |
| implementation_loss_db | 1 | dB |
| modulation_loss_db | 0 | dB |
