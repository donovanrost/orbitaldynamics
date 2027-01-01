# Prepared batch iterations

[FitReplay](../support/fit_replay.ex) records [these rows](fit_arc.txt) from
the frozen Elixir fit and Foundation QR. These are parity data. Independent
checks use the dense linear solver and the Orekit batch reference.

The mixed trial uses [the measurement arc](measurement_arc.md), including the
disabled observation. The terminal trial uses 24 correlated ITRF fixes, every
8 s from +8 through +192 s on the same LEO scenario. These are simulated
fixes from the unperturbed orbit. Only prepared measurements and trial
propagation enter the replay. Six prior rows and 144 scalar measurements
yield two blocks of 64 and a tail of 22.

Both cases estimate J2000 position (km) and velocity (km/s) at 830000000 UTC
seconds on the Foundation epoch scale. All arrays are in row order, lower
factors packed through the diagonal. Indices and counts are decimal.
Other numbers are hexadecimal binary64, most significant byte first.

- `mixed` or `terminal` carries the update count, current six-vector, scales,
  prior mean, prior Cholesky factor, dense inverse lower factor, edit limits
  for 1, 2 and 6 components and convergence tolerance.
- `previous` carries cost and normalized correction. All previous terminal
  observations were accepted with zero consecutive increases.
- `sample` gives a zero-based slot, propagated trial state and 6×6 transition.
  Terminal samples append the prepared J2000 observation.
- Observation lines give status, dimension and first and last sample slots,
  then the noise factor. Terminal rows next give the inverse axis transform
  and original noise factor. Mixed PV rows use the measurement fixture for
  these. Each line ends with raw and whitened residuals and squared distance.
  Disabled rows contain only the status.
- `solution` gives the scaled step, normalized correction, cost, prior cost
  and WRMS. The decision follows. A converged decision carries the epoch
  covariance, correlation and covariance at the last sample. The estimate
  is the evaluated six-vector, without applying the final step.
