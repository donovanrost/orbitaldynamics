# Prepared measurement arc

[measurement_arc.txt](measurement_arc.txt) freezes the first two observation
groups from the LEO case in [StationFitTest](../station_fit_test.exs) and a
correlated ITRF PV series. The scenario starts at 830000000 UTC seconds on
the Foundation epoch scale. The initial trial position differs by
(0.004, −0.006, 0.002) km. The states are trial samples from the degree-two
variational propagation. Station observations use the original synthetic
measurements, with one angle pair disabled to check ordering. The terrestrial
fixes are the trial states expressed in ITRF, so they check frame and
covariance arithmetic. These are parity cases. The Orekit station and
tracking references supply independent measurements.

Read rows in file order. Tags, enabled flags and elapsed whole seconds are
plain text. Remaining numbers are hexadecimal IEEE binary64 words, most
significant byte first. Arrays use row order. Positions are km, velocities
km/s, angular velocities rad/s and angles radians.

- `state seconds` carries J2000 position and velocity, then the ITRF to
  J2000 rotation matrix and target-axis angular velocity.
- `site name seconds` carries J2000 origin, velocity, east, north, up,
  angular velocity and spin axis, then spin, sine mask, gravitational
  parameter, J2, equatorial radius and altitude. Sites are fixed and dry
  with no refraction or delay model.
- `kind enabled start end name` carries observed values, covariance,
  expected prediction and one Cartesian Jacobian per distinct endpoint.
  Range and integrated rate use half of the two-way path at receive tags.
  Azimuth and elevation use the downlink with a 2π azimuth period.
  There are no parameter biases.
- `gnss_pv enabled start end itrf` carries source PV and covariance,
  expected J2000 PV and covariance, inverse Jacobian and packed lower
  Cholesky factor of the source covariance.
