use orbital_j2::State;
use orbital_orientation::{celestial, era, polar};
use orbital_trajectory::geometry;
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
    for (row, [x, y, z]) in [
        (
            q.0,
            [
                0.9999998323037157,
                0.55819848691685e-9,
                -0.5791308491611282e-3,
            ],
        ),
        (
            q.1,
            [
                -0.238426164267044e-7,
                0.9999999991917469,
                -0.402057911016967e-4,
            ],
        ),
        (
            q.2,
            [
                0.5791308486706011e-3,
                0.4020579816732961e-4,
                0.9999998314954628,
            ],
        ),
        (
            w.0,
            [
                0.9999999999999675,
                -0.1367174580728847e-10,
                0.2550602379999972e-6,
            ],
        ),
        (
            w.1,
            [
                0.141462494795703e-10,
                0.9999999999982695,
                -0.1860359246998866e-5,
            ],
        ),
        (
            w.2,
            [
                -0.2550602379741215e-6,
                0.1860359247002414e-5,
                0.999999999998237,
            ],
        ),
    ] {
        close(row.0, x, 1e-12);
        close(row.1, y, 1e-12);
        close(row.2, z, 1e-12);
    }
}

fn eclipse() {
    // Body-centred inertial coordinates in km. At x=-10 the Sun is 100 km
    // away. Concentric angular disks of radii pi/6 and pi/12 mask 1/4.
    let disk = |x, radius| geometry([x, 0., 0.], [90., 0., 0.], (50., radius));
    let small = 10. * (6_f64.sqrt() - 2_f64.sqrt()) / 4.;
    close(disk(-10., small).unwrap().visible(), 0.75, 1e-12);
    assert_eq!(disk(10., small).unwrap().visible(), 1.);
    assert_eq!(disk(-10., 6.).unwrap().visible(), 0.);
    assert!(disk(30., small).is_none());
}

fn coast() {
    // Equatorial inertial circle, km and seconds. Disable the zonal term.
    let mu: f64 = 398600.4418;
    let r = 7000.;
    let v = (mu / r).sqrt();
    let quarter = FRAC_PI_2 * r / v;
    let mut state = State {
        t: 0.,
        r: [r, 0., 0.],
        v: [0., v, 0.],
    };
    // 256 steps of <0.00614 rad. RK4 global error scales as phase step
    // to the fourth (~1.42e-9). Allow 1e-8 of each characteristic scale.
    assert!(state.advance(quarter, quarter / 256., mu, 0.));
    close(state.t, quarter, 1e-9);
    for i in 0..3 {
        close(state.r[i], [0., r, 0.][i], r * 1e-8);
        close(state.v[i], [-v, 0., 0.][i], v * 1e-8);
    }
}

fn main() {
    orientation();
    eclipse();
    coast();
}
