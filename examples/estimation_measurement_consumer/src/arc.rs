// Replay the prepared trial states. No propagation or estimator is hidden here.
use orbital_estimation_measurement::*;
use std::collections::BTreeMap;

fn take<const N: usize>(v: &mut &[f64]) -> [f64; N] {
    let (head, rest) = v.split_at(N);
    *v = rest;
    head.try_into().unwrap()
}
fn check(actual: impl IntoIterator<Item = f64>, expected: &[f64]) {
    let actual: Vec<_> = actual.into_iter().collect();
    assert_eq!(actual.len(), expected.len());
    for (i, (x, y)) in actual.iter().zip(expected).enumerate() {
        assert!(
            (x - y).abs() <= 2e-11 * y.abs().max(1.),
            "component {i}: {x} vs {y}"
        );
    }
}
fn numbers(words: &[&str]) -> Vec<f64> {
    words
        .iter()
        .map(|x| f64::from_bits(u64::from_str_radix(x, 16).unwrap()))
        .collect()
}
pub fn prepared() -> (Vec<Outcome>, Vec<Fix<6>>) {
    let data = include_str!(concat!(env!("CARGO_MANIFEST_DIR"), "/measurement_arc.txt"));
    let mut states = vec![];
    let mut transforms = BTreeMap::new();
    let mut sites = BTreeMap::new();
    let mut rows = vec![];
    for line in data.lines() {
        let fields: Vec<_> = line.split_whitespace().collect();
        match fields.as_slice() {
            ["state", t, words @ ..] => {
                let v = numbers(words);
                let v = &mut v.as_slice();
                let state = take(v);
                let rotation = Kinematic {
                    matrix: std::array::from_fn(|_| take(v)),
                    omega: take(v),
                };
                transforms.insert(
                    *t,
                    (
                        states.len(),
                        Transform {
                            rotation,
                            offset: None,
                        },
                    ),
                );
                states.push(state);
                assert!(v.is_empty());
            }
            ["site", id, t, words @ ..] => {
                let data = numbers(words);
                let v = &mut data.as_slice();
                let site = Site {
                    origin: take(v),
                    velocity: take(v),
                    drift: None,
                    east: take(v),
                    north: take(v),
                    up: take(v),
                    omega: take(v),
                    axis: take(v),
                    spin: v[0],
                    min_sin: v[1],
                    mu: v[2],
                    j2: v[3],
                    radius: v[4],
                    height: v[5],
                    atmosphere: None,
                    refraction: false,
                };
                assert_eq!(v.len(), 6);
                sites.insert((*id, *t), site);
            }
            [kind, enabled, a, b, id, words @ ..] => {
                rows.push((*kind, *enabled == "1", *a, *b, *id, numbers(words)))
            }
            _ => panic!("invalid fixture row"),
        }
    }
    let mut fixes = vec![];
    let mut indices = vec![];
    for (kind, _, a, b, _, data) in &rows {
        let (index, transform) = transforms[a];
        indices.push(if a == b {
            vec![index]
        } else {
            vec![index, transforms[b].0]
        });
        if *kind == "gnss_pv" {
            let v = &mut data.as_slice();
            let fix = transform
                .prepare::<6>(take(v), std::array::from_fn(|_| take(v)))
                .unwrap();
            check(
                fix.observed
                    .into_iter()
                    .chain(fix.covariance.into_iter().flatten())
                    .chain(fix.inverse.into_iter().flatten())
                    .chain(
                        fix.raw_lower
                            .iter()
                            .enumerate()
                            .flat_map(|(i, r)| r[..=i].iter().copied()),
                    ),
                v,
            );
            fixes.push(fix);
        }
    }
    let mut pv = fixes.iter();
    let observations: Vec<_> = rows
        .iter()
        .zip(&indices)
        .map(|((kind, enabled, a, b, id, data), idx)| {
            let at = |t| Endpoint {
                receiver: &sites[&(*id, t)],
                path: Path::TwoWay(Scale::Half),
                tag: Tag::Receive,
            };
            let model = match *kind {
                "gnss_pv" => Model::Pv(pv.next().unwrap()),
                "integrated_rate" => Model::IntegratedRate {
                    start: at(*a),
                    end: at(*b),
                    seconds: b.parse::<f64>().unwrap() - a.parse::<f64>().unwrap(),
                    observed: data[0],
                },
                "range" => Model::Station {
                    kind: Kind::Range,
                    at: at(*a),
                    observed: &data[..1],
                },
                "azel" => Model::Station {
                    kind: Kind::AzEl,
                    at: at(*a),
                    observed: &data[..2],
                },
                _ => panic!("unknown kind"),
            };
            Observation {
                model,
                indices: idx,
                enabled: *enabled,
                biases: &[],
                periods: if *kind == "azel" {
                    &[Some(std::f64::consts::TAU), None]
                } else {
                    &[]
                },
            }
        })
        .collect();
    let results = replay(&observations, &states).unwrap();
    assert_eq!(results.len(), 22);
    for ((kind, enabled, a, _, _, data), result) in rows.iter().zip(&results) {
        if !enabled {
            assert!(matches!(result, Outcome::Disabled));
            continue;
        }
        let Outcome::Evaluated {
            prediction: p,
            residuals,
        } = result
        else {
            panic!("unexpected exclusion")
        };
        let n = p.values.len();
        if *kind == "gnss_pv" {
            assert_eq!(p.values, states[transforms[a].0]);
            check(residuals.iter().copied(), &[0.; 6]);
        } else {
            check(
                p.values
                    .iter()
                    .copied()
                    .chain(p.start.iter().copied().flatten())
                    .chain(p.end.iter().flatten().copied().flatten()),
                &data[n + n * n..],
            );
            check(
                residuals.iter().copied(),
                &data[..n]
                    .iter()
                    .zip(&p.values)
                    .map(|(x, y)| x - y)
                    .collect::<Vec<_>>(),
            );
        }
    }
    assert_eq!(
        replay(&observations, &states[..1]).unwrap_err(),
        (0, Error::MissingState)
    );
    (results, fixes)
}
