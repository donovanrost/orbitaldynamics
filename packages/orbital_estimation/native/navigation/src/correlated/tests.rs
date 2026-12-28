use super::*;
use core::array::from_fn;

struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}

type Dense = [[f64; 12]; 12];
fn sandwich(a: Dense, p: Dense) -> Dense {
    let ap: Dense = from_fn(|i| from_fn(|j| (0..12).map(|k| a[i][k] * p[k][j]).sum()));
    from_fn(|i| from_fn(|j| (0..12).map(|k| ap[i][k] * a[j][k]).sum()))
}

fn compare(filter: &Augmented<Host>, x: [f64; 12], p: Dense) {
    let orbit = filter.navigator().estimate().unwrap().orbit;
    let mut l = [[0.; 12]; 12];
    for (i, row) in l.iter_mut().enumerate() {
        for (j, v) in row.iter_mut().enumerate().take(i + 1) {
            *v = if i < 6 {
                orbit.factor[index(i, j)]
            } else {
                filter.rows[index(i, j) - 21]
            };
        }
        assert!(row[i] > 0.);
    }
    for i in 0..12 {
        let estimate = if i < 6 {
            orbit.state[i]
        } else {
            filter.bias[i - 6]
        };
        assert!((x[i] - estimate).abs() < 1e-7 * p[i][i].sqrt());
        for j in 0..12 {
            let value: f64 = l[i].iter().zip(l[j]).map(|(x, y)| x * y).sum();
            assert!((value - p[i][j]).abs() < 1e-10 * (p[i][i] * p[j][j]).sqrt());
        }
    }
}

#[test]
fn dense_scalar_joseph_through_gap() {
    let model = Receiver {
        white: [0.003, 0.00002],
        stationary: [0.005, 0.00004],
        rho: 0.8,
    };
    let initial = [6778., 0., 0., 0., 4.6, 6.13];
    let mut filter = Augmented::<Host>::new(0, initial, model, false).unwrap();
    let mut work = Workspace::default();
    let mut scratch = Scratch::default();
    let mut p = [[0.; 12]; 12];
    let mut x = [0.; 12];
    x[..6].copy_from_slice(&initial);
    let identity: Dense = from_fn(|i| from_fn(|j| if i == j { 1. } else { 0. }));
    for i in 0..6 {
        let b = model.stationary[i / 3].powi(2);
        p[i][i] = b + model.white[i / 3].powi(2);
        p[i][6 + i] = -b;
        p[6 + i][i] = -b;
        p[6 + i][6 + i] = b;
    }
    compare(&filter, x, p);
    for k in 1..=8 {
        // Share only the separately verified dynamics and transition.
        filter
            .orbit
            .profile
            .integrate::<Host>(&from_fn(|i| x[i]), &mut scratch, &());
        let mut a = [[0.; 12]; 12];
        for i in 0..6 {
            x[i] = scratch.flow[i][0];
            x[i + 6] *= model.rho;
            a[i][..6].copy_from_slice(&scratch.flow[i][1..]);
            a[i + 6][i + 6] = model.rho;
        }
        p = sandwich(a, p);
        for i in 0..6 {
            p[i + 6][i + 6] += model.stationary[i / 3].powi(2) * (1. - model.rho.powi(2));
            if i < 3 {
                p[i][i] += 1e-11 * 72000.;
                p[i + 3][i] += 1e-11 * 1800.;
                p[i][i + 3] += 1e-11 * 1800.;
                p[i + 3][i + 3] += 1e-11 * 60.;
            }
        }
        let z = from_fn(|i| x[i] + model.white[i / 3] * (i as f64 - 2.));
        let present = !(2..=5).contains(&k);
        let r = filter.step(k * MINUTE, present.then_some(&z), &mut work);
        if present {
            let mut nis = 0.;
            for j in 0..6 {
                let w = model.white[j / 3].powi(2);
                let s = w + p[j][j] + p[j + 6][j + 6] + 2. * p[j][j + 6];
                let gain = p.map(|row| (row[j] + row[j + 6]) / s);
                let v = z[j] - x[j] - x[j + 6];
                nis += v * v / s;
                let mut update = identity;
                for i in 0..12 {
                    update[i][j] -= gain[i];
                    update[i][j + 6] -= gain[i];
                    x[i] += gain[i] * v;
                }
                p = sandwich(update, p);
                for i in 0..12 {
                    for k in 0..12 {
                        p[i][k] += gain[i] * w * gain[k];
                    }
                }
            }
            assert_eq!(r.status, Accepted);
            assert!((r.nis.unwrap() - nis).abs() < 1e-7);
        } else {
            assert_eq!(r.status, Missing);
        }
        compare(&filter, x, p);
    }
}
