//! Same-epoch scalar observations followed by recorded ground updates.
use orbital_estimation_filter::{
    Decision, Error, Input, Projection, ReplayError, Stage, Workspace,
};

fn main() {
    // Prior x=1, variance 9. Two independent measurements 6 and 2,
    // each with variance 16, in the same axes and at the same epoch.
    let first = Input {
        state: &[1.0],
        factor: &[3.0],
        columns: 1,
        residual: &[5.0],
        projection: Projection::Design {
            h: &[1.0],
            noise_lower: &[4.0],
        },
        raw_transform: None,
        threshold: Some(1.0),
    };
    let mut workspace = Workspace::default();
    let initial = workspace.update(first).unwrap();
    assert_eq!(initial.nis, 1.0);
    let Decision::Accepted { state, factor } = &initial.decision else {
        panic!("gate equality")
    };
    let second = Input {
        state,
        factor,
        residual: &[2.0 - state[0]],
        ..first
    };
    let replay = workspace.replay(&[first, second]).unwrap();
    assert_eq!(replay[0], initial);
    let Decision::Accepted { state, factor } = &replay[1].decision else {
        panic!("second update")
    };
    // Independent scalar information sum.
    let variance = 1.0 / (1.0 / 9.0 + 2.0 / 16.0);
    let mean = variance * (1.0 / 9.0 + 8.0 / 16.0);
    assert!((state[0] - mean).abs() < 1e-12);
    assert!((factor[0] * factor[0] - variance).abs() < 1e-12);
    let singular = Input {
        projection: Projection::Projected {
            projected: &[0.0],
            noise: &[0.0],
        },
        ..first
    };
    let malformed = Input {
        columns: 0,
        ..first
    };
    assert_eq!(
        workspace.replay(&[first, singular, malformed]),
        Err(ReplayError {
            index: 1,
            cause: Error::SingularInnovation
        })
    );
    // Two zero pivots must not hide overflow in the discarded posterior.
    let overflow = Input {
        state: &[0.; 3],
        factor: &[0., 0., 0., 0., 1.6e308, -1.6e308],
        columns: 2,
        projection: Projection::Projected {
            projected: &[6., 18.],
            noise: &[1.],
        },
        residual: &[38.],
        ..first
    };
    assert_eq!(
        workspace.update(overflow),
        Err(Error::Overflow(Stage::Joint))
    );
    for line in include_str!("../filter_update.txt").lines() {
        check_record(line, &mut workspace);
    }
    println!(
        "Recorded updates matched. Two observations give mean {mean} and variance {variance}."
    );
}

fn values(text: &str) -> Vec<f64> {
    assert_eq!(text.len() % 16, 0);
    (0..text.len())
        .step_by(16)
        .map(|i| f64::from_bits(u64::from_str_radix(&text[i..i + 16], 16).unwrap()))
        .collect()
}

fn check_record(line: &str, workspace: &mut Workspace) {
    let fields: Vec<_> = line.split_whitespace().collect();
    let &[
        name,
        mode,
        n,
        m,
        p,
        q,
        gate,
        x,
        l,
        h,
        r,
        b,
        status,
        x1,
        l1,
        s,
        lower,
        nis,
        white,
    ] = fields.as_slice()
    else {
        panic!("bad fixture")
    };
    let [n, m, p, q] = [n, m, p, q].map(|v| v.parse::<usize>().unwrap());
    let [x, l, h, r, b] = [x, l, h, r, b].map(values);
    assert_eq!((x.len(), r.len(), l.len()), (n, m, n * p));
    let projection = match mode {
        "design" => Projection::Design {
            h: &h,
            noise_lower: &b,
        },
        "projected" => {
            assert_eq!(b.len(), m * q);
            Projection::Projected {
                projected: &h,
                noise: &b,
            }
        }
        _ => panic!("unknown mode"),
    };
    let update = workspace
        .update(Input {
            state: &x,
            factor: &l,
            columns: p,
            residual: &r,
            projection,
            threshold: (gate != "-").then(|| values(gate)[0]),
            raw_transform: None,
        })
        .unwrap();
    let (decision, state, factor) = match update.decision {
        Decision::Accepted { state, factor } => ("accepted", state, factor),
        Decision::Edited => ("edited", x, l),
    };
    assert_eq!(decision, status, "{name}");
    let d = update.innovation;
    for (key, actual, expected) in [
        ("state", state, x1),
        ("factor", factor, l1),
        ("covariance", d.covariance, s),
        ("lower", d.lower, lower),
        ("nis", vec![update.nis], nis),
        ("white", d.white, white),
    ] {
        let expected = values(expected);
        assert_eq!(actual.len(), expected.len());
        for (i, (x, y)) in actual.iter().zip(expected).enumerate() {
            assert_eq!(x.to_bits(), y.to_bits(), "{name} {key}[{i}]");
        }
    }
}
