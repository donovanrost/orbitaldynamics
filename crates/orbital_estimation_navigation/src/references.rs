use super::*;
use std::{print, println, vec::Vec};
struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
type Nav = Navigator<Host>;

fn parse(line: &str) -> Vec<f64> {
    line.split(',').map(|v| v.parse().unwrap()).collect()
}
fn diagonal(pos: f64, vel: f64) -> Factor {
    let mut l = [0.; 21];
    for i in [0, 2, 5, 9, 14, 20] {
        l[i] = if i < 6 { pos } else { vel };
    }
    l
}
fn expand(l: &Factor) -> Matrix {
    core::array::from_fn(|i| {
        core::array::from_fn(|j| {
            (0..=i.min(j))
                .map(|k| l[i * (i + 1) / 2 + k] * l[j * (j + 1) / 2 + k])
                .sum()
        })
    })
}
fn compare(p: &Prior, x: &[f64], l: &[f64], max: &mut [f64; 2]) {
    assert!(valid(&p.factor));
    for i in 0..6 {
        let start = i * (i + 1) / 2;
        let sigma = l[start..=start + i]
            .iter()
            .map(|x| x * x)
            .sum::<f64>()
            .sqrt();
        max[0] = max[0].max((p.state[i] - x[i]).abs() / sigma);
        for k in start..=start + i {
            max[1] = max[1].max((p.factor[k] - l[k]).abs() / sigma);
        }
    }
}
#[test]
fn drift_reference() {
    let mut lines = include_str!("../dev/drift.csv").lines();
    let mut max = [0.; 2];
    let mut s = Scratch::default();
    let mut nav = Nav::gnss_minute_unedited();
    nav.profile = Profile::new::<Host>(60., 2, 1e-11, 0., 0.);
    nav.profile.edit = false;
    let [a, b, c] = nav.profile.noise;
    for (v, w) in [(a * a, 7.2e-7), (a * b, 1.8e-8), (b * b + c * c, 6e-10)] {
        assert!((v / w - 1.).abs() < 5e-16);
    }
    for (name, count) in [("prefix", 4), ("gap", 5), ("precise", 1), ("correlated", 1)] {
        assert_eq!(lines.next(), Some(name));
        let d = parse(lines.next().unwrap());
        let prior = Prior {
            tag: 0,
            last_accepted: 0,
            state: d[..6].try_into().unwrap(),
            factor: d[6..27].try_into().unwrap(),
        };
        nav.initialize(&prior).unwrap();
        nav.profile.integrate::<Host>(&prior.state, &mut s, &());
        for (i, row) in s.flow.iter().enumerate() {
            for j in 0..6 {
                assert_eq!(
                    row[j + 1],
                    if j == i {
                        1.
                    } else if j == i + 3 {
                        60.
                    } else {
                        0.
                    }
                );
            }
        }
        for t in 1..=count {
            let r = parse(lines.next().unwrap());
            let f = Fix {
                tag: t * MINUTE,
                value: r[1..7].try_into().unwrap(),
                covariance: core::array::from_fn(|i| d[27 + 6 * i..33 + 6 * i].try_into().unwrap()),
            };
            let obs = (r[0] == 1.).then_some(&f);
            assert_eq!(
                nav.step(f.tag, obs, &mut s).status,
                if obs.is_some() { Accepted } else { Missing }
            );
            let p = &nav.estimate().unwrap().orbit;
            compare(p, &r[7..13], &r[13..34], &mut max);
            let dense = expand(&p.factor);
            for k in 0..6 {
                let mut var = 0.;
                for i in 0..6 {
                    for j in 0..6 {
                        var += r[40 + i * 6 + k] * dense[i][j] * r[40 + j * 6 + k];
                    }
                }
                assert!((var / r[34 + k] - 1.).abs() <= 1e-5);
            }
            if t == count {
                print!("dense {name}");
                for x in dense.iter().flatten() {
                    print!(" {x}");
                }
                println!();
            }
        }
    }
    println!("drift {max:?}");
    assert!(max.into_iter().all(|v| v <= 1e-8));
}

#[test]
fn central() {
    let mut n = Nav::gnss_minute();
    n.profile = Profile::new::<Host>(30., 6, 1e-12, 398600.4418, 0.);
    n.profile.edit = false;
    let mut max = [0.; 2];
    let mut count = 0;
    let mut s = Scratch::default();
    for line in include_str!("../../../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/reference.csv").lines(){
        let (kind,values)=line.split_once(',').unwrap();
        if !matches!(kind,"pv-prior"|"pv"){continue}
        let d=parse(values);
        let pv=|start:usize|core::array::from_fn(|i|d[start+i]/1000.);
        let offset=2+d[1] as usize;
        let mut l=[0.;21];
        for i in 0..6 {for j in 0..=i {
            let mut v=d[offset+6+i*6+j]/1e6;
            for k in 0..j {v-=l[i*(i+1)/2+k]*l[j*(j+1)/2+k];}
            l[i*(i+1)/2+j]=if i==j {v.sqrt()}else{v/l[j*(j+1)/2+j]};
        }}
        let state:State=pv(offset);
        if kind=="pv-prior" {
            n.initialize(&Prior{tag:0,last_accepted:0,state,factor:l}).unwrap();
        }else{
            let f=Fix{tag:(d[0]*1e9) as i64,value:pv(2),covariance:expand(&diagonal(0.003,0.000015))};
            assert_eq!(n.step(f.tag,Some(&f),&mut s).status,Accepted);
            compare(&n.estimate().unwrap().orbit,&state,&l,&mut max);
            count+=1;
        }
    }
    println!("central {max:?}");
    assert_eq!(count, 8);
    assert!(max.into_iter().all(|v| v <= 1e-4));
}

#[test]
fn j2() {
    let mut max = [0.; 2];
    let mut errors = [0_f64; 3];
    let mut s = Scratch::default();
    let mut n = Nav::gnss_minute();
    let lines = include_str!("../dev/j2.csv").lines();
    assert_eq!(lines.clone().count(), 5);
    for line in lines {
        let d = parse(line);
        let state = d[..6].try_into().unwrap();
        let factor = diagonal(0.005, 0.00005);
        n.initialize(&Prior {
            tag: 0,
            last_accepted: 0,
            state,
            factor,
        })
        .unwrap();
        let mut long = n.profile;
        long.steps = 10;
        long.integrate::<Host>(&state, &mut s, &());
        for (k, err) in errors.iter_mut().take(2).enumerate() {
            let delta = (k * 3..k * 3 + 3)
                .map(|i| (s.flow[i][0] - d[i + 6]).powi(2))
                .sum::<f64>()
                .sqrt();
            *err = err.max(delta);
        }
        for i in 0..6 {
            for j in 0..6 {
                errors[2] = errors[2].max((s.flow[i][1 + j] - d[12 + 6 * i + j]).abs());
            }
        }
        let f = Fix {
            tag: MINUTE,
            value: d[48..54].try_into().unwrap(),
            covariance: expand(&factor),
        };
        assert_eq!(n.step(MINUTE, Some(&f), &mut s).status, Accepted);
        compare(&n.estimate().unwrap().orbit, &d[54..60], &d[60..], &mut max);
    }
    println!("J2 km, km/s, STM {errors:?}, posterior {max:?}");
    assert!(errors[0] <= 5e-5 && errors[1] <= 5e-7 && errors[2] <= 2e-5);
    assert!(max.into_iter().all(|v| v <= 0.05));
}

#[test]
fn counts_saturate_and_terminal_failures_do_not_advance_again() {
    let mut n = Nav::gnss_minute_unedited();
    let mut s = Scratch::default();
    let p = Prior {
        state: [6778., 0., 0., 0., 4., 6.],
        factor: diagonal(0.005, 0.00005),
        tag: 0,
        last_accepted: 0,
    };
    n.initialize(&p).unwrap();
    let e = n.estimate.as_mut().unwrap();
    e.missing = u32::MAX;
    e.rejected = u32::MAX;
    assert_eq!(n.step(MINUTE, None, &mut s).status, Missing);
    let f = Fix {
        tag: 2 * MINUTE,
        value: [f64::MAX; 6],
        covariance: expand(&p.factor),
    };
    assert_eq!(n.step(f.tag, Some(&f), &mut s).status, NumericalError);
    assert_eq!(n.step(3 * MINUTE, None, &mut s).status, RestartRequired);
    let e = n.estimate().unwrap();
    assert_eq!((e.rejected, e.missing, e.accepted), (u32::MAX, u32::MAX, 0));
    assert_eq!(e.orbit.tag, 2 * MINUTE);
    n.initialize(&Prior {
        state: [0.; 6],
        ..p
    })
    .unwrap();
    assert_eq!(n.step(MINUTE, None, &mut s).status, NumericalError);
    let e = n.estimate().unwrap();
    assert_eq!((e.rejected, e.missing, e.accepted), (0, 0, 0));
    assert_eq!(e.orbit.tag, 0);
    assert_eq!(e.orbit.factor, p.factor);
}

#[test]
fn committed_health_and_status_define_quality() {
    use orbital_foundation_estimate_tag::{Scenario, ScenarioEpoch};
    let mut nav = Nav::gnss_minute();
    let epoch = ScenarioEpoch(Gps(-1));
    let missing = ScenarioEpoch(Gps(i64::MAX)).map(nav.tag()).unwrap();
    assert_eq!(missing.quality, Quality::Missing);
    assert_eq!(missing.age_at(Scenario(0)), None);
    let prior = Prior {
        tag: -1,
        last_accepted: -1,
        state: [6778., 0., 0., 0., 4., 6.],
        factor: diagonal(0.005, 0.00005),
    };
    nav.initialize(&prior).unwrap();
    let initial = nav.tag();
    assert_eq!(initial.source, Source::RecordedEstimate);
    assert_eq!(ScenarioEpoch(Gps(0)).map(initial), None);
    let mapped = epoch.map(initial).unwrap();
    assert_eq!(mapped.sample, Scenario(0));
    assert!(mapped.covers(Scenario(300_000_000_000)));
    assert!(!mapped.covers(Scenario(300_000_000_001)));
    let mut scratch = Scratch::default();
    assert_eq!(nav.step(-1, None, &mut scratch).status, Duplicate);
    assert_eq!(nav.tag(), initial);
    for tick in 1..=6 {
        nav.step(tick * MINUTE - 1, None, &mut scratch);
        let tag = nav.tag();
        assert_eq!(tag.sample, Gps(tick * MINUTE - 1));
        assert_eq!(tag.valid_through, initial.valid_through);
        assert_eq!(
            tag.quality,
            if tick <= 5 {
                Quality::Valid
            } else {
                Quality::Invalid
            }
        );
    }
    assert_eq!(nav.tag().age_at(Gps(6 * MINUTE)), Some(1));

    for valid in [true, false] {
        for (statuses, healthy) in [
            (
                &[
                    Initialized,
                    Accepted,
                    Missing,
                    InvalidInput,
                    Late,
                    OffGrid,
                    NonSpdCovariance,
                    InnovationGate,
                ][..],
                true,
            ),
            (
                &[
                    NotInitialized,
                    Duplicate,
                    NumericalError,
                    Expired,
                    RestartRequired,
                ][..],
                false,
            ),
        ] {
            for &status in statuses {
                let e = nav.estimate.as_mut().unwrap();
                e.valid = valid;
                e.outcome = status.into();
                assert_eq!(
                    nav.tag().quality,
                    if valid && healthy {
                        Quality::Valid
                    } else {
                        Quality::Invalid
                    },
                    "{status:?} {valid}"
                );
            }
        }
    }
    for t in [i64::MIN, i64::MAX] {
        nav.initialize(&Prior {
            tag: t,
            last_accepted: t,
            ..prior
        })
        .unwrap();
        let mapped = ScenarioEpoch(Gps(t)).map(nav.tag()).unwrap();
        assert_eq!(
            mapped.valid_through,
            Scenario(if t == i64::MAX { 0 } else { 300_000_000_000 })
        );
    }
}

#[test]
fn synchronous_references() {
    type V = [f64; 3];
    fn norm(v: V) -> f64 {
        v.iter().map(|x| x * x).sum::<f64>().sqrt()
    }
    fn axes(r: V, v: V) -> [V; 3] {
        let unit = |x: V| x.map(|a| a / norm(x));
        let cross = |[x, y, z]: V, [a, b, c]: V| [y * c - z * b, z * a - x * c, x * b - y * a];
        let radial = unit(r);
        let normal = unit(cross(r, v));
        [
            cross(normal, radial),
            normal.map(|x| -x),
            radial.map(|x| -x),
        ]
    }
    let mut nav = Nav::gnss_minute();
    let mut worst = [[0f64; 5]; 2];
    let mut counts = [0; 2];
    for line in include_str!("../dev/kinematics.csv").lines() {
        let (model, row) = line.split_once(',').unwrap();
        let index = match model {
            "j2" => 0,
            "kepler" => 1,
            _ => panic!(),
        };
        counts[index] += 1;
        let (ns, values) = row.split_once(',').unwrap();
        let t = ns.parse().unwrap();
        let expected = parse(values);
        if t == 0 {
            nav = Nav::gnss_minute();
            if index == 1 {
                nav.profile = Profile::new::<Host>(60., 2, 1e-11, 398600.4418, 0.);
            }
            nav.initialize(&Prior {
                tag: 0,
                last_accepted: 0,
                state: expected[..6].try_into().unwrap(),
                factor: diagonal(0.005, 0.00005),
            })
            .unwrap();
        }
        let k = nav.kinematics(t).unwrap();
        let mut errors = [0.; 5];
        for (i, values) in [k.r, k.v, k.a, k.j].into_iter().enumerate() {
            errors[i] = norm(core::array::from_fn(|j| values[j] - expected[3 * i + j]));
        }
        let reference = axes(
            expected[..3].try_into().unwrap(),
            expected[3..6].try_into().unwrap(),
        );
        let chord = axes(k.r, k.v)
            .iter()
            .flatten()
            .zip(reference.iter().flatten())
            .map(|(a, b)| (a - b).powi(2))
            .sum::<f64>()
            .sqrt();
        errors[4] = 2. * (chord / 8f64.sqrt()).asin();
        for (i, limit) in [1e-5, 1e-8, 1e-10, 1e-12, 1e-8].into_iter().enumerate() {
            assert!(errors[i] <= limit, "{model} {t}: {errors:?}");
            worst[index][i] = worst[index][i].max(errors[i]);
        }
        if t == MINUTE {
            nav.step(t, None, &mut Scratch::default());
            let joined = nav.kinematics(t).unwrap();
            assert_eq!(k.r.map(f64::to_bits), joined.r.map(f64::to_bits));
            assert_eq!(k.v.map(f64::to_bits), joined.v.map(f64::to_bits));
        }
    }
    assert_eq!(counts, [45, 18]);
    println!("J2 and Kepler maxima {worst:?}");
}
