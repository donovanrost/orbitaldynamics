use crate::{packed::Layout, Coefficients, Error, Field, Outputs, MAX_DEGREE};

type Pair = [f64; 2];
// Absent terms differ from explicit zeros when preserving signed zero.
type Channel = Vec<Option<Pair>>;

fn index(n: usize, m: usize) -> usize {
    n * (n + 1) / 2 + m
}

fn add(slot: &mut Option<Pair>, [c, s]: Pair) {
    *slot = Some(match *slot {
        None => [c, s],
        Some([a, b]) => [a + c, b + s],
    });
}

// Shift the Cartesian derivatives onto the coefficients. Keep the grouping
// of the ground preparation, including the special m=0 and m=1 factors.
fn derivatives(input: &[Option<Pair>], degree: usize, order: usize) -> [Channel; 3] {
    let mut x = vec![None; index(degree + 2, 0)];
    let mut y = x.clone();
    let mut z = x.clone();
    for n in 0..=degree {
        let ratio = (2 * n + 1) as f64 / (2 * n + 3) as f64;
        for m in 0..=n.min(order) {
            let Some([c, s]) = input[index(n, m)] else {
                continue;
            };
            let i = index(n + 1, m);
            let upper =
                (ratio * (n + m + 2) as f64 * (n + m + 1) as f64 * if m == 0 { 0.5 } else { 1. })
                    .sqrt();
            let u = if m == 0 { upper } else { upper / 2. };
            add(&mut x[i + 1], [-u * c, -u * s]);
            add(&mut y[i + 1], [u * s, -u * c]);
            if m > 0 {
                let l = 0.5
                    * (ratio
                        * (n - m + 2) as f64
                        * (n - m + 1) as f64
                        * if m == 1 { 2. } else { 1. })
                    .sqrt();
                add(&mut x[i - 1], [l * c, if m == 1 { 0. } else { l * s }]);
                add(&mut y[i - 1], [l * s, if m == 1 { 0. } else { -l * c }]);
            }
            let k = -(ratio * (n - m + 1) as f64 * (n + m + 1) as f64).sqrt();
            z[i] = Some([k * c, if m == 0 { 0. } else { k * s }]);
        }
    }
    [x, y, z]
}

fn pack(
    layout: Layout,
    degree: usize,
    order: usize,
    channels: &[Channel],
    first: f64,
    second: f64,
) -> Result<Vec<u8>, Error> {
    let mut out = Vec::with_capacity(layout.packed_len(degree, order)?);
    let mut write = |v: f64| out.extend_from_slice(&v.to_ne_bytes());
    for m in 0..=order {
        write(((2 * m + 3) as f64 / (2 * m + 2) as f64 * if m == 0 { 2. } else { 1. }).sqrt());
        for n in m..=degree {
            if n == m {
                write(0.);
                write(0.);
            } else {
                let den = (n - m) * (n + m);
                write((((2 * n + 1) * (2 * n - 1)) as f64 / den as f64).sqrt());
                // At n=1 the numerator is zero and the denominator negative.
                let num = (2 * n + 1) * ((n - 1) * (n - 1) - m * m);
                write((num as f64 / ((2 * n as i64 - 3) * den as i64) as f64).sqrt());
            }
            for (j, ch) in channels.iter().enumerate() {
                let scale = if j < 3 { first } else { second };
                for v in ch.get(index(n, m)).copied().flatten().unwrap_or_default() {
                    let scaled = v * scale;
                    if !scaled.is_finite() {
                        return Err(Error::NonFinite);
                    }
                    write(scaled);
                }
            }
        }
    }
    Ok(out)
}

impl Field {
    /// Validate a complete triangle and build only the requested tables.
    pub fn prepare(source: Coefficients<'_>, outputs: Outputs) -> Result<Self, Error> {
        let Coefficients {
            degree,
            order,
            mu_km3_s2: mu,
            radius_km: radius,
            pairs,
        } = source;
        if degree > MAX_DEGREE {
            return Err(Error::Degree);
        }
        if order > degree {
            return Err(Error::Order);
        }
        let expected = index(degree + 1, 0);
        if pairs.len() != expected {
            return Err(Error::Length {
                expected,
                actual: pairs.len(),
            });
        }
        let first = mu / (radius * radius);
        let second = mu / (radius * radius * radius);
        let valid = |x: f64| x.is_finite() && x > 0.;
        if !valid(mu)
            || !valid(radius)
            || !valid(first)
            || (outputs != Outputs::Acceleration && !valid(second))
        {
            return Err(Error::Constant);
        }
        let mut input = Vec::with_capacity(expected);
        for n in 0..=degree {
            for m in 0..=n {
                let [c, s] = pairs[index(n, m)];
                if !c.is_finite()
                    || !s.is_finite()
                    || (m == 0 && s != 0.)
                    || (m > order && [c, s] != [0.; 2])
                {
                    return Err(Error::Coefficient);
                }
                input.push(Some([c, s]));
            }
        }
        let mut channels = Vec::from(derivatives(&input, degree, order));
        let acceleration = if outputs != Outputs::Partials {
            Some(pack(
                Layout::Acceleration,
                degree + 1,
                order + 1,
                &channels,
                first,
                second,
            )?)
        } else {
            None
        };
        let partials = if outputs != Outputs::Acceleration {
            let [xx, xy, xz] = derivatives(&channels[0], degree + 1, order + 1);
            let [_, yy, yz] = derivatives(&channels[1], degree + 1, order + 1);
            channels.extend([xx, xy, xz, yy, yz]);
            Some(pack(
                Layout::Partials,
                degree + 2,
                order + 2,
                &channels,
                first,
                second,
            )?)
        } else {
            None
        };
        Ok(Self {
            degree,
            order,
            radius,
            acceleration,
            partials,
        })
    }
}
