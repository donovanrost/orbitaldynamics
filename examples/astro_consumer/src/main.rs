use orbital_j2::{Coast, Controls as CoastControls, State, Zonal};
use orbital_orientation::{Table, celestial, era, polar};
use orbital_trajectory::{DiskRadii, foreground};
use std::f64::consts::FRAC_PI_2;

fn close(value: f64, expected: f64, tolerance: f64) {
    assert!(
        (value - expected).abs() <= tolerance,
        "{value} vs {expected}"
    );
}

// ERFA src/t_erfa_c.c, t_era00, t_c2ixys and t_pom00. Angles in radians.
// JD(UT1) 2400000.5 + 54388.0 is 2843.5 days after J2000.0.
fn orientation() {
    close(era(2843.5 * 86400., 0.), 0.4022837240028158, 1e-12);
    let q = celestial((
        0.5791308486706011e-3,
        0.4020579816732961e-4,
        -0.1220040848472272e-7,
    ));
    let w = polar((2.55060238e-7, 1.860359247e-6, -0.13671745807288915e-10));
    for (row, [x, y, z], [tx, ty, tz]) in [
        (
            q.0,
            [
                0.9999998323037157,
                0.55819848691685e-9,
                -0.5791308491611282e-3,
            ],
            [1e-12; 3],
        ),
        (
            q.1,
            [
                -0.238426164267044e-7,
                0.9999999991917469,
                -0.402057911016967e-4,
            ],
            [1e-12; 3],
        ),
        (
            q.2,
            [
                0.5791308486706011e-3,
                0.4020579816732961e-4,
                0.9999998314954628,
            ],
            [1e-12; 3],
        ),
        (
            w.0,
            [
                0.9999999999999675,
                -0.1367174580728847e-10,
                0.2550602379999972e-6,
            ],
            [1e-12, 1e-16, 1e-16],
        ),
        (
            w.1,
            [
                0.141462494795703e-10,
                0.9999999999982695,
                -0.1860359246998866e-5,
            ],
            [1e-16, 1e-12, 1e-16],
        ),
        (
            w.2,
            [
                -0.2550602379741215e-6,
                0.1860359247002414e-5,
                0.999999999998237,
            ],
            [1e-16, 1e-16, 1e-12],
        ),
    ] {
        close(row.0, x, tx);
        close(row.1, y, ty);
        close(row.2, z, tz);
    }
}

fn eclipse() {
    // Body-centred inertial coordinates in km. At x=-10 the Sun is 100 km
    // away. In the planar angular-disk model the visible area fraction
    // is 1 - (pi/12)^2 / (pi/6)^2 = 3/4.
    let disk = |x, radius| {
        foreground(
            [x, 0., 0.],
            [90., 0., 0.],
            DiskRadii {
                source_km: 50.,
                occulter_km: radius,
            },
        )
    };
    let small = 10. * (6_f64.sqrt() - 2_f64.sqrt()) / 4.;
    close(disk(-10., small).unwrap().visible(), 0.75, 1e-12);
    assert_eq!(disk(10., small).unwrap().visible(), 1.);
    assert_eq!(disk(-10., 6.).unwrap().visible(), 0.);
    assert!(disk(30., small).is_err());
}

fn coast() {
    // Equatorial inertial circle, km and seconds. Disable the zonal term.
    let mu: f64 = 398600.4418;
    let r = 7000.;
    let v = (mu / r).sqrt();
    let quarter = FRAC_PI_2 * r / v;
    let mut state = State {
        time_s: 0.,
        position_km: [r, 0., 0.],
        velocity_km_s: [0., v, 0.],
    };
    // With 256 steps, the phase step is <0.00614 rad. Its fourth power
    // (~1.42e-9) sets the RK4 global error scale, not the error coefficient.
    // Allow margin for truncation and rounding at 1e-8 of each scale.
    let model = Coast::from_prepared(mu, Zonal { km5_s2: 0. }).unwrap();
    state
        .advance(
            &model,
            CoastControls {
                remaining_s: quarter,
                max_step_s: quarter / 256.,
                max_steps: 257,
            },
        )
        .unwrap();
    close(state.time_s, quarter, 1e-9);
    for i in 0..3 {
        close(state.position_km[i], [0., r, 0.][i], r * 1e-8);
        close(state.velocity_km_s[i], [-v, 0., 0.][i], v * 1e-8);
    }
}

// Synthetic daily UTC epochs, constant TAI−UTC, zero pole and identity bias.
fn checked_orientation() {
    use orbital_orientation::{
        DailyRow, Days, Grid, Instant, Leap, Leaps, Pole, Policy, Records, Scale,
    };
    let pole = Pole {
        grid: Grid {
            first_tt_s: 0.,
            step_s: 86400.,
            samples: Records::new(&[[0.; 3]; 6]),
        },
        last_tt_s: 86400.,
        bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
    };
    let day = |utc, offset| DailyRow::new(utc, offset, -32., [0.; 2], [0.; 2], Policy::default());
    let data = [day(0., 32.), day(86400., 32.)];
    let days = Days::new(Records::new(&data)).unwrap();
    let table = Table::new(pole, None, Some(days)).unwrap();
    let entries = [Leap::new(0, 32).unwrap()];
    let leaps = Leaps::new(Records::new(&entries)).unwrap();
    let resolved = table
        .resolve(
            Instant { sec: 43200, fs: 0 },
            Scale::Utc,
            None,
            &leaps,
            orbital_orientation::Predicted::Accept,
        )
        .unwrap();
    close(resolved.tt_s, 43264.184, 1e-11);
    let matrix = table.orientation(43200.).unwrap();
    close(matrix[0][0], era(43200., 0.).cos(), 1e-12);
    for invalid in [day(-86400., 32.), day(86400., -86400.)] {
        assert!(Days::new(Records::new(&[data[0], invalid])).is_err());
    }
}

fn main() {
    checked_orientation();
    orientation();
    eclipse();
    coast();
}
