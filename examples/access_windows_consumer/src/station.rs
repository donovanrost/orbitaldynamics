//! Direct queries from Vallado verification cases 00005 and 08195.
//! Each input supplies a bounded CIP grid, PyERFA states and independently
//! bisected ITRF rise/set times in seconds relative to the element epoch.
use orbital_events_access::{Access, Controls, Direction, Limits, Orientation, Site};
use orbital_orientation::{
    Earth, Eop, Fixed, Grid, Leap, Leaps, Pole, Predicted, Rates, Records, Table,
};
use orbital_sgp4_ephemeris::{Gravity, MeanElements, Mode, Sgp4};
use orbital_trajectory::ephemeris::*;
use std::f64::consts::{PI, TAU};

fn check(input: &str, dat: i64, name: &str, span_s: [f64; 2]) {
    let mut lines = input.lines();
    let fields = lines.next().unwrap().split_whitespace().collect::<Vec<_>>();
    let epoch = Instant {
        sec: fields[0].parse().unwrap(),
        fs: fields[1].parse().unwrap(),
    };
    let value = |i: usize| fields[i].parse::<f64>().unwrap();
    let mean = MeanElements {
        bstar: value(3),
        eccentricity: value(4),
        argument_of_perigee_rad: value(5).to_radians(),
        inclination_rad: value(6).to_radians(),
        mean_anomaly_rad: value(7).to_radians(),
        mean_motion_rad_per_min: value(8) / (1440. / TAU),
        raan_rad: value(9).to_radians(),
    };
    let [start, end] = span_s.map(|dt| shifted(epoch, dt).unwrap());
    let orbit = Sgp4::new(mean, epoch, Gravity::Wgs72, Mode::Improved, [start, end]).unwrap();

    let numbers = |line: &str| {
        line.split_whitespace()
            .map(|x| x.parse::<f64>().unwrap())
            .collect::<Vec<_>>()
    };
    let table = numbers(lines.next().unwrap());
    let (samples, tail) = table[12..].as_chunks::<3>();
    assert!(tail.is_empty());
    let pole = Pole {
        grid: Grid {
            first_tt_s: table[0],
            step_s: table[2],
            samples: Records::new(samples),
        },
        last_tt_s: table[1],
        bias: std::array::from_fn(|i| std::array::from_fn(|j| table[3 + 3 * i + j])),
    };
    let rad = PI / 648000.;
    let eop = Eop {
        ut1_minus_utc_s: 0.317,
        x_pole_rad: 0.15 * rad,
        y_pole_rad: -0.27 * rad,
        dx_rad: 0.22 * (rad / 1000.),
        dy_rad: -0.14 * (rad / 1000.),
    };
    let leaps = [Leap::new(start.sec - 1, dat).unwrap()];
    let earth = Earth {
        table: Table::new(pole, None, None).unwrap(),
        leaps: Leaps::new(Records::new(&leaps)).unwrap(),
        fixed: Some(Fixed::civil(
            eop,
            Rates {
                ut1_rate: -0.0013 / 86400.,
                ..Rates::default()
            },
        )),
        predicted: Predicted::Reject,
    };
    let view = orbit.gcrf(&earth);
    let domain = view.domain();
    let rows: Vec<_> = lines.by_ref().take(3).map(numbers).collect();
    assert_eq!(rows.len(), 3);
    for row in rows.iter().chain(rows.iter().rev()) {
        let at = domain
            .clock
            .split(shifted(epoch, row[0] * 60.).unwrap())
            .unwrap();
        let state = view.state_at(at).unwrap();
        let teme = orbit.state_at(at).unwrap();
        let edge = earth
            .teme_to_itrf(orbital_orientation::Epoch {
                label: at.dated(domain.clock).unwrap(),
                scale: Scale::Utc,
            })
            .unwrap();
        let (r, v) = edge.apply(teme.position.position_km, teme.velocity_km_s);
        assert_eq!(
            view.position_at(at).unwrap().position_km.map(f64::to_bits),
            state.position.position_km.map(f64::to_bits)
        );
        assert_eq!(state, view.state_at(at).unwrap());
        for (i, (x, y)) in r
            .into_iter()
            .chain(v)
            .chain(state.position.position_km)
            .chain(state.velocity_km_s)
            .zip(&row[1..])
            .enumerate()
        {
            assert!((x - y).abs() <= if i % 6 < 3 { 2e-8 } else { 2e-9 });
        }
    }

    let Some(crossings) = lines.next() else {
        return;
    };
    // Equatorial Greenwich station, zero geometric mask. No resampling.
    let access = Access::new(
        &view,
        Orientation::Eop {
            earth: &earth,
            scale: Scale::Utc,
        },
    )
    .unwrap();
    let site = Site::geodetic(0., 0., 0., 6378.137, 1. / 298.257223563, 0.).unwrap();
    let controls = Controls {
        step_s: 60.,
        limits: Limits {
            tolerance_s: 0.001,
            max_iterations: 64,
        },
        max_evaluations: 100000,
        value_tolerance_deg: 1e-9,
    };
    let mut grid = access
        .grid([domain.span.start, domain.span.end], controls)
        .unwrap();
    let report = grid.ground_search(site).unwrap();
    assert!(report.issues.is_empty());
    let expected = numbers(crossings);
    let mut visible = expected[0] == 1.;
    assert_eq!(report.events.len(), expected.len() - 1);
    assert!(!report.events.is_empty());
    assert_eq!(
        report.windows.len(),
        (report.events.len() + usize::from(visible)).div_ceil(2)
    );
    assert_eq!(report.windows[0].start.crossing.is_none(), visible);
    for (event, offset) in report.events.iter().zip(&expected[1..]) {
        let root = epoch.project() + offset;
        assert!(event.bracket_s[0] <= root && root <= event.bracket_s[1]);
        assert_eq!(
            event.direction,
            if visible {
                Direction::Decreasing
            } else {
                Direction::Increasing
            }
        );
        // Check frame motion at the refined time, independently of the
        // position-only scan. At Greenwich, positive fixed x velocity
        // carries the spacecraft above the zero-elevation plane.
        let trial = Epoch::native(event.time_s).unwrap();
        let state = view.state_at(trial).unwrap();
        assert_eq!(
            state.position.position_km.map(f64::to_bits),
            view.position_at(trial)
                .unwrap()
                .position_km
                .map(f64::to_bits)
        );
        let teme = orbit.state_at(trial).unwrap();
        let edge = earth
            .teme_to_itrf(orbital_orientation::Epoch {
                label: teme.position.epoch.dated(domain.clock).unwrap(),
                scale: Scale::Utc,
            })
            .unwrap();
        let (fixed, velocity) = edge.apply(teme.position.position_km, teme.velocity_km_s);
        let width = event.bracket_s[1] - event.bracket_s[0];
        assert!((fixed[0] - 6378.137).abs() <= velocity[0].abs() * width + 1e-9);
        assert!(match event.direction {
            Direction::Increasing => velocity[0] > 0.,
            Direction::Decreasing => velocity[0] < 0.,
            _ => false,
        });
        visible = !visible;
    }
    assert_eq!(
        report.windows.last().unwrap().end.crossing.is_none(),
        visible
    );
    // Clip a second search strictly inside the first pass.
    let first = &report.windows[0];
    let inside = [first.start.time_s + 1., first.end.time_s - 1.];
    let clipped = access
        .grid(inside.map(|t| Epoch::native(t).unwrap()), controls)
        .unwrap()
        .ground_search(site)
        .unwrap();
    assert!(clipped.issues.is_empty() && clipped.events.is_empty());
    assert_eq!(clipped.windows.len(), 1);
    assert_eq!(
        [
            clipped.windows[0].start.time_s,
            clipped.windows[0].end.time_s
        ],
        inside
    );
    for w in report.windows {
        println!(
            "{name} {:.6}..{:.6} UTC seconds from epoch",
            w.start.time_s - epoch.project(),
            w.end.time_s - epoch.project()
        );
    }
}

pub fn run() {
    check(include_str!("near.txt"), 32, "00005", [0., 86400.]);
    check(
        include_str!("negative.txt"),
        32,
        "04632",
        [-5184. * 60., 0.],
    );
    check(include_str!("deep.txt"), 33, "08195", [0., 86400.]);
}
