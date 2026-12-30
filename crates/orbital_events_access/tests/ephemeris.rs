use orbital_events_access::{Anchor, Anchors, Arc, Orientation, Site};
use orbital_trajectory::ephemeris::*;

fn at(t: f64) -> Epoch {
    Epoch::native(t).unwrap()
}
fn knot(epoch: Instant, t: f64) -> Anchor {
    Anchor {
        epoch,
        position_km: [7000. + t * t * t, 2. * t, t * t],
        velocity_km_s: [3. * t * t, 2., 2. * t],
    }
}
fn check(e: &Anchors, at: Epoch) -> State {
    let p = e.position_at(at).unwrap();
    let s = e.state_at(at).unwrap();
    assert_eq!(p.epoch, s.position.epoch);
    assert_eq!(
        p.position_km.map(f64::to_bits),
        s.position.position_km.map(f64::to_bits)
    );
    s
}
#[test]
fn exact_labels_and_projected_collisions() {
    let a = Instant {
        sec: 800000000,
        fs: 123456789012345,
    };
    let b = Instant {
        sec: a.sec + 2,
        fs: 987654321098765,
    };
    let h = 2.86419753208642;
    assert_eq!(gap(a, b), Some(h));
    assert_ne!(h, b.project() - a.project());
    let rows = [knot(a, 0.), knot(b, h)];
    let clock = Clock::J2000(Scale::Tdb);
    let e = Anchors::new(&rows, Frame::Gcrf, clock).unwrap();
    let span = e.domain().span;
    assert!(span.include_start && span.include_end);
    for row in rows {
        let t = row.epoch.project();
        assert_ne!(instant(t), Ok(row.epoch));
        for q in [at(t), clock.split(row.epoch).unwrap()] {
            let s = check(&e, q);
            assert_eq!(s.position.epoch.dated(clock), Ok(row.epoch));
            assert_eq!(s.position.position_km, row.position_km);
            assert_eq!(s.velocity_km_s, row.velocity_km_s);
        }
        for dt in [-1e-9, 1e-9] {
            let other = shifted(row.epoch, dt).unwrap();
            assert_eq!(other.project(), t);
            let q = clock.split(other).unwrap();
            assert_eq!(e.state_at(q), Err(OrbitError::Resolution(q)));
            assert_eq!(e.position_at(q), Err(OrbitError::Resolution(q)));
            assert!(Anchors::new(&[row, knot(other, 1.)], Frame::Gcrf, clock).is_err());
        }
    }
    for t in [
        a.project().next_up(),
        a.project() + 1.,
        b.project().next_down(),
    ] {
        let dt = t - a.project();
        let s = check(&e, at(t));
        assert_eq!(
            s.position.epoch.dated(clock),
            instant(t).map_err(|_| OrbitError::InvalidQuery)
        );
        assert!((s.position.position_km[0] - (7000. + dt * dt * dt)).abs() < 1e-11);
        assert!((s.velocity_km_s[0] - 3. * dt * dt).abs() < 1e-11);
    }
    for t in [a.project().next_down(), b.project().next_up()] {
        assert_eq!(e.position_at(at(t)), Err(OrbitError::OutsideSpan(at(t))));
    }
    let q = Clock::J2000(Scale::Utc).split(a).unwrap();
    assert_eq!(e.position_at(q), Err(OrbitError::Mismatch));
    assert!(Anchors::new(&rows, Frame::Teme, clock).is_err());
    assert!(Anchors::new(
        &rows,
        Frame::Gcrf,
        Clock::Relative {
            zero: a,
            scale: Scale::Tt
        }
    )
    .is_err());
}

#[test]
fn synthetic_look_uses_projected_offset_and_split_rotation() {
    let rows = [-10., 10.].map(|t| knot(instant(t).unwrap(), t));
    let e = Anchors::new(&rows, Frame::Eme2000, Clock::Local).unwrap();
    let arc = Arc::new(
        &rows,
        Frame::Eme2000,
        Orientation::ConstantRotation {
            rate_rad_s: 0.5,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap();
    let site = Site::fixed([0.; 3], [1., 0., 0.], 0.).unwrap();
    for edge in [-8_f64, 8.] {
        for t in [edge.next_down(), edge, edge.next_up()] {
            let s = check(&e, at(t));
            let look = arc.look(site, t).unwrap();
            assert_eq!(
                s.position.position_km.map(f64::to_bits),
                look.spacecraft_inertial_km.map(f64::to_bits)
            );
            assert!((s.velocity_km_s[0] - 3. * t * t).abs() < 1e-11);
            assert_eq!(
                s.position.epoch.dated(Clock::Local),
                Err(OrbitError::Mismatch)
            );
        }
    }
}

#[test]
fn finite_knots_do_not_guarantee_a_finite_interior() {
    let mut rows = [0., 10.].map(|t| knot(instant(t).unwrap(), t));
    rows[0].velocity_km_s[0] = f64::MAX;
    let e = Anchors::new(&rows, Frame::Gcrf, Clock::Local).unwrap();
    check(&e, at(0.));
    check(&e, at(10.));
    assert_eq!(
        e.position_at(at(5.)),
        Err(OrbitError::NumericalRange(at(5.)))
    );
    let arc = Arc::new(
        &rows,
        Frame::Gcrf,
        Orientation::ConstantRotation {
            rate_rad_s: 0.,
            angle_at_zero_rad: 0.,
        },
    )
    .unwrap();
    assert!(arc
        .look(Site::fixed([0.; 3], [1., 0., 0.], 0.).unwrap(), 5.)
        .is_err());
}

#[test]
fn search_matches_projected_hits_at_integer_rollover() {
    // The fractional part rounds into a different second on projection.
    for sec in [-800_000_000, 800_000_000] {
        let a = Instant {
            sec,
            fs: 999_999_999_999_999,
        };
        assert_eq!(a.project(), (sec + 1) as f64);
        let b = Instant {
            sec: sec + 1,
            fs: 250_000_000_000_000,
        };
        let rows = [knot(a, 0.), knot(b, 0.25)];
        let e = Anchors::new(&rows, Frame::Gcrf, Clock::Local).unwrap();
        let t = a.project();
        assert!(e.position_at(at(t.next_down())).is_err());
        assert_eq!(
            check(&e, at(t)).position.epoch.original(Clock::Local),
            Ok(Some(a))
        );
        check(&e, at(t.next_up()));
        check(&e, at(b.project()));
    }
}
