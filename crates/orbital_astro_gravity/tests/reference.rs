use orbital_astro_gravity::{Coefficients, Field, Outputs, Partials};

const SPOTS: &str = include_str!("../../../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/spot.csv");
const ORACLE: &str = include_str!("../../../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/oracle.csv");
const BITS: &str = include_str!("../../../packages/orbital_astro/test/fixtures/gravity/static.txt");

fn field(d: usize, m: usize, pairs: &[[f64; 2]]) -> Field {
    Field::prepare(
        Coefficients {
            degree: d,
            order: m,
            mu_km3_s2: 398600.4415,
            radius_km: 6378.1363,
            pairs,
        },
        Outputs::Both,
    )
    .unwrap()
}

// Same dimensionless inputs as the Orekit synthetic.gfc generator.
fn synthetic(degree: usize, order: usize, monopole: f64) -> Field {
    let mut pairs = vec![];
    for n in 0..=degree {
        for m in 0..=n {
            let scale = 1e-7 / (1 + n * n) as f64;
            pairs.push(match (n, m) {
                (0, 0) => [monopole, 0.],
                (1, _) => [0.; 2],
                (2, 0) => [-0.00048416537, 0.],
                _ if m > order => [0.; 2],
                _ => [
                    scale * (((37 * n + 47 * m) % 101) as f64 - 50.),
                    if m == 0 {
                        0.
                    } else {
                        scale * (((67 * n + 29 * m) % 103) as f64 - 51.)
                    },
                ],
            });
        }
    }
    field(degree, order, &pairs)
}

fn relative(actual: &[f64], expected: &[f64], limit: f64) {
    assert_eq!(actual.len(), expected.len());
    let diff = actual
        .iter()
        .zip(expected)
        .map(|(a, b)| (a - b).powi(2))
        .sum::<f64>();
    let norm = expected.iter().map(|x| x * x).sum::<f64>();
    assert!(
        (diff / norm).sqrt() < limit,
        "relative error {}",
        (diff / norm).sqrt()
    );
}

fn compare(f: &Field, row: &str, a: f64, h: f64) {
    let values: Vec<f64> = row.split(',').map(|v| v.parse().unwrap()).collect();
    let r = values[..3].try_into().unwrap();
    let p = f.partials(r).unwrap();
    relative(&f.acceleration(r).unwrap(), &values[3..6], a);
    relative(&p.acceleration, &values[3..6], a);
    relative(p.gradient.as_flattened(), &values[6..], h);
}

#[test]
fn orekit_noncentral_spots() {
    for d in [20, 70, 120] {
        let f = synthetic(d, d, 0.);
        let prefix = format!("{d},");
        let mut count = 0;
        for row in SPOTS.lines().filter_map(|line| line.strip_prefix(&prefix)) {
            compare(&f, row, 1e-12, 1e-10);
            count += 1;
        }
        assert_eq!(count, 21);
    }
}

#[test]
fn degree_360_scalar_potential_oracle() {
    let mut pairs = vec![[0.; 2]; 361 * 362 / 2];
    for m in [0, 1, 2, 360] {
        pairs[360 * 361 / 2 + m] = [(m + 1) as f64 * 1e-9, -(m as f64) * 1e-10];
    }
    let f = field(360, 360, &pairs);
    assert_eq!(ORACLE.lines().count(), 4);
    for row in ORACLE.lines() {
        compare(&f, row, 2e-11, 2e-11)
    }
}

#[test]
fn gradient_by_richardson_differences() {
    for d in [120, 360] {
        let f = synthetic(d, d, 0.);
        let r = [6800., 1050., -720.];
        let mut fd = [[0.; 3]; 3];
        for j in 0..3 {
            let eval = |h| {
                let mut p = r;
                p[j] += h;
                f.acceleration(p).unwrap()
            };
            let (a, b, c, e) = (eval(0.5), eval(-0.5), eval(1.), eval(-1.));
            for i in 0..3 {
                fd[i][j] = (4. * (a[i] - b[i]) - (c[i] - e[i]) / 2.) / 3.;
            }
        }
        relative(
            f.partials(r).unwrap().gradient.as_flattened(),
            fd.as_flattened(),
            1e-8,
        );
    }
}

#[test]
fn matching_ground_bits() {
    assert_eq!(BITS.lines().count(), 16);
    for line in BITS.lines() {
        let mut tokens = line.split_whitespace();
        let d = tokens.next().unwrap().parse().unwrap();
        let m = tokens.next().unwrap().parse().unwrap();
        let r = std::array::from_fn(|_| tokens.next().unwrap().parse().unwrap());
        let f = synthetic(d, m, 1.);
        let Partials {
            acceleration,
            gradient: g,
        } = f.partials(r).unwrap();
        let bits = f
            .acceleration(r)
            .unwrap()
            .into_iter()
            .chain(acceleration)
            .chain([g[0][0], g[0][1], g[0][2], g[1][1], g[1][2]])
            .map(|x| format!("{:016X}", x.to_bits()))
            .collect::<String>();
        assert_eq!(bits, tokens.next().unwrap(), "degree {d}, order {m}, {r:?}");
    }
}

#[test]
fn individual_low_degree_terms_on_x_axis() {
    let x = 8000.0_f64;
    let a = 398600.4415 / x.powi(2);
    let b = a * (6378.1363 / x).powi(2);
    let j = 0.001 / 2.;
    let c = 2e-4 * 15.0_f64.sqrt() / 2.;
    let s = -3e-4 * 15.0_f64.sqrt() / 2.;
    // Isolate each potential term to avoid masking small errors by the monopole.
    for (index, pair, accel, diag, xy, tol) in [
        (0, [1., 0.], [-a, 0., 0.], [2. * a, -a, -a], 0., 1e-15),
        (
            3,
            [-2. * j / 5.0_f64.sqrt(), 0.],
            [-3. * b * j, 0., 0.],
            [12. * b * j, -3. * b * j, -9. * b * j],
            0.,
            1e-14,
        ),
        (
            5,
            [2e-4, -3e-4],
            [-3. * b * c, 2. * b * s, 0.],
            [12. * b * c, -7. * b * c, -5. * b * c],
            -8. * b * s,
            1e-14,
        ),
    ] {
        let d = if index == 0 { 0 } else { 2 };
        let mut pairs = vec![[0.; 2]; (d + 1) * (d + 2) / 2];
        pairs[index] = pair;
        let f = field(d, d, &pairs);
        let p = f.partials([x, 0., 0.]).unwrap();
        relative(&p.acceleration, &accel, tol);
        let [xx, yy, zz] = diag;
        relative(
            p.gradient.as_flattened(),
            &[xx, xy, 0., xy, yy, 0., 0., 0., zz].map(|v| v / x),
            tol,
        );
    }
}
