// Independent direct-PV update check. Only the prediction comes from K0.
use orbital_estimation_navigation::{Estimate, Fix, Matrix, Prior, State};
use std::array::from_fn;

fn dot(a: State, b: State) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}

fn covariance(p: &Prior) -> Matrix {
    let l: Matrix = from_fn(|i| {
        from_fn(|j| {
            if j <= i {
                p.factor[i * (i + 1) / 2 + j]
            } else {
                0.
            }
        })
    });
    from_fn(|i| from_fn(|j| dot(l[i], l[j])))
}

pub fn verify(prediction: &Prior, f: &Fix, estimate: &Estimate) {
    let p = covariance(prediction);
    let post = covariance(&estimate.orbit);
    let mut l = [[0.; 6]; 6];
    for i in 0..6 {
        for j in 0..=i {
            let x = p[i][j] + f.covariance[i][j] - dot(l[i], l[j]);
            l[i][j] = if i == j { x.sqrt() } else { x / l[j][j] };
        }
    }
    let solve = |b: State| {
        let mut x = [0.; 6];
        for i in 0..6 {
            x[i] = (b[i] - dot(l[i], x)) / l[i][i];
        }
        for i in (0..6).rev() {
            for j in i + 1..6 {
                x[i] -= l[j][i] * x[j];
            }
            x[i] /= l[i][i];
        }
        x
    };
    let residual = from_fn(|i| f.value[i] - prediction.state[i]);
    let w = solve(residual);
    let nis = dot(residual, w);
    assert!((nis - estimate.outcome.nis.unwrap()).abs() <= 1e-9 * nis.max(1.));
    for i in 0..6 {
        let sigma = post[i][i].sqrt();
        assert!(post[i][i] < p[i][i]);
        let x = prediction.state[i] + dot(p[i], w);
        assert!((x - estimate.orbit.state[i]).abs() <= 1e-9 * sigma);
        let column = solve(p[i]);
        for j in 0..6 {
            let value = p[i][j] - dot(p[j], column);
            assert!((value - post[i][j]).abs() <= 1e-9 * sigma * post[j][j].sqrt());
        }
    }
}
