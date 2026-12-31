//! Vallado TEME of date, with GMST82 only (no equinox corrections).
use super::*;

// Keep UTC and DUT1 separate in the fractional day, as in the ground tree.
fn gmst82(seconds: f64, dut1: f64) -> f64 {
    let t = (seconds + dut1) / 3_155_760_000.;
    let fraction = seconds % 86400. + dut1;
    let polynomial = ((-6.2e-6 * t + 0.093104) * t + 8_640_184.812866) * t + 67310.54841;
    let angle = ((fraction + polynomial) * (TAU / 86400.)) % TAU;
    if angle < 0. {
        angle + TAU
    } else {
        angle
    }
}

fn terrestrial(epoch: Epoch, t: StateTime) -> Rotation {
    let angle = if epoch.scale == Scale::Utc {
        gmst82(epoch.label.project(), t.eop.ut1_minus_utc_s)
    } else {
        gmst82(t.ut1.project(), 0.)
    };
    let (c, s) = axial(angle);
    let w = polar((t.eop.x_pole_rad, t.eop.y_pole_rad, 0.));
    mul(
        [w.0.into(), w.1.into(), w.2.into()],
        [[c, s, 0.], [-s, c, 0.], [0., 0., 1.]],
    )
}

fn forward(epoch: Epoch, t: StateTime) -> Result<Kinematic, OrientationError> {
    let matrix = terrestrial(epoch, t);
    // Frozen poles and zero s′ on this leg. The third column is PEF z
    // expressed in ITRF. LOD modifies the spin, not the sidereal angle.
    let rate = spin(t.rates.ut1_rate);
    let omega = matrix.map(|r| r[2] * rate);
    if !omega.iter().all(|x| x.is_finite()) {
        return Err(OrientationError::NumericalRange);
    }
    Ok(Kinematic { matrix, omega })
}

impl Earth<'_> {
    /// Passive TEME → ITRF state rotation including Earth spin.
    pub fn teme_to_itrf(&self, epoch: Epoch) -> Result<Kinematic, OrientationError> {
        forward(epoch, self.resolve_state(epoch)?)
    }

    /// Compose TEME → ITRF first, then invert the complete CIO tree edge
    /// (including CIP, s′ and pole rates). Both legs use the same sample.
    pub fn teme_to_gcrf(&self, epoch: Epoch) -> Result<Kinematic, OrientationError> {
        let t = self.resolve_state(epoch)?;
        let first = forward(epoch, t)?;
        let last = self
            .table
            .kinematic(t, Axes::Gcrf, Direction::Inverse, Order::Tree)?;
        Ok(last.compose(first))
    }

    /// Same ordered product as the state path, without requiring derivatives.
    pub fn teme_to_gcrf_matrix(&self, epoch: Epoch) -> Result<Rotation, OrientationError> {
        let t = self
            .table
            .resolve_time::<false>(epoch, self.fixed, &self.leaps, self.predicted)?;
        let last = self.table.matrix(
            Resolved {
                tt_s: t.tt.project(),
                era_rad: t.era_rad,
                eop: t.eop,
            },
            Axes::Gcrf,
            Direction::Inverse,
        )?;
        Ok(mul(last, terrestrial(epoch, t)))
    }
}

#[test]
fn erfa_gmst82() {
    // ERFA t_gmst82, JD 2400000.5 + 53736.0 UT1.
    // https://github.com/liberfa/erfa/blob/master/src/t_erfa_c.c
    let seconds = (2400000.5 + 53736. - 2451545.) * 86400.;
    assert!((gmst82(seconds, 0.) - 1.754174981860675).abs() < 1e-12);
}
