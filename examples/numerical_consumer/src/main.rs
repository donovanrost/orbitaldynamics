//! A circular EME2000 coast and sampled visibility for an idealized rotating Earth.
use orbital_astro_numerical::{Cartesian, Cursor, EarthView, Error, Gravity, Settings};
use orbital_trajectory::ephemeris::{
    Clock, Ephemeris, Frame, Instant, Scale, StateEphemeris, shifted,
};

fn main() {
    let zero = Instant {
        sec: 850_000_000,
        fs: 123_456_789_123_456,
    };
    let gravity = Gravity {
        mu_km3_s2: 398_600.4418,
        zonal_km5_s2: None,
    };
    let radius = 7000.;
    let speed = (gravity.mu_km3_s2 / radius).sqrt();
    let initial = Cartesian {
        position_km: [radius, 0., 0.],
        velocity_km_s: [0., speed, 0.],
    };
    let origin = Clock::J2000(Scale::Tdb).split(zero).unwrap().coordinate_s();
    let settings = Settings {
        retain_steps: 256,
        max_step_s: 120.,
        ..Settings::default()
    };
    let mut arc = Cursor::new(gravity, initial, origin, 7200., settings, &[]).unwrap();
    let samples = [0., 1e-9, 60., 60., 7200.].map(|dt| arc.sample(dt).unwrap());
    assert_eq!(samples[2], samples[3]);
    assert!(samples[1].position_km[1] > 0.);
    let view = EarthView::eme2000(arc.history().unwrap(), zero, Scale::Tdb).unwrap();
    let clock = Clock::Relative {
        zero,
        scale: Scale::Tdb,
    };
    view.domain().bind(Frame::Eme2000, clock).unwrap();

    // Equatorial station at longitude zero at the reference epoch. Positive
    // line-of-sight projection on the local vertical means above the horizon.
    let mut visible = 0;
    for i in 0..=120 {
        let dt = i as f64 * 60.;
        let epoch = clock.split(shifted(zero, dt).unwrap()).unwrap();
        let state = view.state_at(epoch).unwrap();
        let [x, y, _] = state.position.position_km;
        let angle = dt * 7.292115e-5;
        let up = x * angle.cos() + y * angle.sin() - 6378.137;
        let expected = radius * (dt * speed / radius - angle).cos() - 6378.137;
        assert_eq!(up > 0., expected > 0.);
        assert!((up - expected).abs() < 1e-3);
        assert!((state.velocity_km_s[0] + speed * (dt * speed / radius).sin()).abs() < 1e-6);
        visible += usize::from(up > 0.);
    }
    assert!((1..121).contains(&visible));
    println!(
        "{visible} visible samples, {:?} integration statistics",
        arc.stats()
    );

    let mut limited = Cursor::new(
        gravity,
        initial,
        origin,
        7200.,
        Settings {
            max_steps: 1,
            ..settings
        },
        &[],
    )
    .unwrap();
    assert_eq!(limited.sample(7200.), Err(Error::MaxStepsExceeded));
}
