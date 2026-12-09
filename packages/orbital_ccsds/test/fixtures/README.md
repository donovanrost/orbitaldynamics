# Orbit Data Message examples

The `gNN` files transcribe figures G-1 through G-5, G-7 through G-14 and G-21 of CCSDS 502.0-B-3, April 2023, editorial change 1. XML schema locations wrapped across printed lines have been joined. The OEM examples contain the published rows with the editorial omission markers removed. G-14 declares a stop at 21:28 but places its covariance at 22:28. Tests preserve the published example as a negative case and extend its stop in memory for round-trip checks. G-21 contains three OMMs. [CCSDS Orbit Data Messages](https://ccsds.org/Pubs/502x0b3e1.pdf)

The catalogue example is synthetic. It illustrates empty required header fields and a leading-decimal number found in catalogue products. The orekit subdirectory contains independent writer output and provenance.
