//! Bind absolute model seconds to Earth orientation without a runtime clock.
mod publication;
use orbital_orientation::{Axes, Direction, Epoch, Order, Scale, V};
use orbital_trajectory::ephemeris::{Clock, instant};

fn near(a: V, b: V, tolerance: f64) {
    for (x, y) in a.into_iter().zip(b) {
        assert!((x - y).abs() < tolerance);
    }
}

fn main() {
    let clock = Clock::J2000(Scale::Tdb);
    publication::each(|start, earth, expected| {
        let table = &earth.table;
        // Integrator stages can revisit an earlier absolute model time.
        let end = start + 6000.;
        for (t, reference) in [start, end, end.next_down(), start + 1., start]
            .into_iter()
            .zip(expected.chunks_exact(6))
        {
            let label = instant(t).unwrap();
            let at = Epoch {
                label,
                scale: Scale::Tdb,
            };
            let resolved = earth.resolve_state(at).unwrap();
            let transform = |direction| {
                table
                    .kinematic(resolved, Axes::Eme2000, direction, Order::Prepared)
                    .unwrap()
            };
            let (r, v) = ([7000., 0., 0.], [0., 7.55, 0.]);
            let (p, u) = transform(Direction::Forward).apply(r, v);
            assert_ne!(resolved.rates.ut1_rate, 0.);
            assert!(resolved.rates.pole_rad_s.iter().all(|x| *x != 0.));
            near(p, reference[..3].try_into().unwrap(), 2e-8);
            near(u, reference[3..].try_into().unwrap(), 2e-11);
            let (back, velocity) = transform(Direction::Inverse).apply(p, u);
            near(back, r, 1e-9);
            near(velocity, v, 1e-12);
        }
        let mut adjacent = instant(end).unwrap();
        adjacent.fs += 1;
        assert!(clock.split(adjacent).unwrap().projected(clock).is_err());
        println!("Earth EME2000 ↔ ITRF at {start} TDB passed");
    });
}
