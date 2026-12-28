use super::*;

fn probability(margin: f64, bound: f64) -> f64 {
    if margin >= bound {
        1.
    } else {
        0.5 * (1. + margin / bound)
    }
}

#[test]
fn margins() {
    for (fraction, p) in [(0., 0.5), (0.5, 0.75), (1., 1.)] {
        assert_eq!(probability(fraction * BAND, BAND), p);
    }
    assert_eq!(probability(0., 0.), 1.);
}

#[derive(Default, Copy, Clone)]
pub(super) struct Check {
    count: usize,
    valid: usize,
    expected: f64,
    variance: f64,
}

impl Check {
    fn add(&mut self, valid: bool, p: f64) {
        self.count += 1;
        self.valid += usize::from(valid);
        self.expected += p;
        self.variance += p * (1. - p);
    }

    pub(super) fn verify(self, k: usize, label: &str) {
        let bound = 5. * self.variance.sqrt() + 1.;
        println!(
            "valid {k} {label} {} {} {:.3} {bound:.3}",
            self.count, self.valid, self.expected
        );
        if self.count >= 30 {
            assert!((self.valid as f64 - self.expected).abs() <= bound);
        }
    }
}

pub(super) type Strata = [[Check; 2]; N + 1];

fn dot(a: Vector, b: Vector) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
fn norm(v: Vector) -> f64 {
    dot(v, v).sqrt()
}

#[derive(Default)]
pub(super) struct Metrics {
    pub settle: f64,
    peak: f64,
    rms: f64,
    invalid: usize,
    recovering: usize,
    longest: usize,
    restart: Option<usize>,
    crossings: usize,
    rate: f64,
    clips: [usize; 3],
    active: usize,
    requested: f64,
    predicted_error: f64,
    delivered_error: f64,
    angle_sum: f64,
    angles: usize,
    pub intervention: bool,
}

pub(super) fn measure(
    cfg: &Config,
    score: &Score,
    rows: &[Row],
    mut strata: Option<&mut Strata>,
    trace: bool,
) -> Metrics {
    let mut m = Metrics {
        clips: score.clips,
        ..Metrics::default()
    };
    let mut negative = false;
    let mut streak = 0;
    let mut first_stop = false;
    for (k, row) in rows.iter().enumerate() {
        let (q, rate, h) = score.trajectory[k];
        let reference = row.input.reference.unwrap().value.attitude;
        let (scalar, error) = score::pointing(reference, q);
        if error > 0.05 {
            m.settle = (k + 1) as f64;
        }
        m.crossings += usize::from(k > 0 && negative != (scalar < 0.));
        negative = scalar < 0.;
        m.rate = m.rate.max(norm(rate));
        let measured = row.input.feedback.unwrap().value;
        m.intervention |= measured.into_iter().any(in_band);
        if k == 600 {
            break;
        }
        let parked = h.map(|v| v.abs() == cfg.spec().wheels[0].capacity_nms);
        let count = parked.into_iter().filter(|v| *v).count();
        if let Some(check) = strata.as_deref_mut() {
            let good = measured.map(|v| v.abs() <= CAP);
            let p = h
                .into_iter()
                .map(|v| probability(CAP - v.abs(), BAND))
                .product();
            check[count][0].add(
                (0..N).all(|i| !parked[i] || good[i]),
                0.5_f64.powi(count as i32),
            );
            check[count][1].add(good.into_iter().all(|v| v), p);
        }
        let next = score.trajectory[k + 1].2;
        let delivered: Vector = from_fn(|j| {
            cfg.spec()
                .wheels
                .iter()
                .enumerate()
                .map(|(i, w)| w.axis[j] * (h[i] - next[i]))
                .sum()
        });
        let cmd = row.command;
        let restart = row.decision.mode == Mode::Active && streak > 0 && m.restart.is_none();
        if trace
            && ((count > 0 && !first_stop)
                || restart
                || (streak == 0 && m.invalid == 0 && row.decision.mode == Mode::Suppressed))
        {
            println!("event {k} {:?} parked={count} error={error:.6} rate={:.6} request={:.6} predicted={:.6} delivered={:.6} h={h:?} raw={measured:?}",row.decision.mode,norm(rate),norm(cmd.body),norm(cmd.reaction),norm(delivered));
        }
        first_stop |= count > 0;
        if row.decision.mode != Mode::Active {
            streak += 1;
            m.longest = m.longest.max(streak);
            if row.decision.mode == Mode::Suppressed {
                assert_eq!(row.decision.causes, BAD_FEEDBACK);
                m.invalid += 1;
            } else {
                m.recovering += 1;
            }
            assert_eq!(delivered, [0.; 3]);
            continue;
        }
        if restart {
            m.restart = Some(streak);
        }
        streak = 0;
        m.active += 1;
        let demand = norm(cmd.body);
        m.requested += demand;
        let deficit = |v: Vector| norm(from_fn(|i| cmd.body[i] - v[i]));
        m.predicted_error += deficit(cmd.reaction);
        m.delivered_error += deficit(delivered);
        let scale = demand * norm(delivered);
        if scale > 0. {
            m.angles += 1;
            m.angle_sum += (dot(cmd.body, delivered) / scale)
                .clamp(-1., 1.)
                .acos()
                .to_degrees();
        }
    }
    if m.settle > 540. {
        m.settle = f64::INFINITY;
    }
    let legacy = &score.errors[..=180];
    m.peak = legacy.iter().copied().fold(0., f64::max);
    m.rms = (legacy.iter().map(|x| x * x).sum::<f64>() / 181.).sqrt();
    m
}

pub(super) fn report(label: &str, data: &[Metrics]) {
    let pass = data.iter().filter(|m| m.settle.is_finite()).count();
    let (lo, hi) = wilson(pass);
    let sum = |f: fn(&Metrics) -> f64| data.iter().map(f).sum::<f64>();
    let clips: [usize; 3] = from_fn(|i| data.iter().map(|m| m.clips[i]).sum());
    let demand = sum(|m| m.requested);
    let restarts: Vec<_> = data.iter().filter_map(|m| m.restart).collect();
    let inactive = data.iter().filter(|m| m.invalid > 0).count();
    let wait = if restarts.is_empty() {
        "none".to_string()
    } else {
        format!(
            "{:.4}",
            restarts.iter().sum::<usize>() as f64 / restarts.len() as f64
        )
    };
    print!("{label} {pass} {lo:.6} {hi:.6} clips={clips:?} active={} deficits={:.6}/{:.6} angle={:.6} interrupted={inactive} resumed={} mean_wait={wait} crossed={}",
        sum(|m| m.active as f64),
        sum(|m| m.predicted_error) / demand,
        sum(|m| m.delivered_error) / demand,
        sum(|m| m.angle_sum) / sum(|m| m.angles as f64),
        restarts.len(),
        data.iter().filter(|m| m.crossings > 0).count()
    );
    distribution("settle", data.iter().map(|m| m.settle));
    distribution("peak", data.iter().map(|m| m.peak));
    distribution("rms", data.iter().map(|m| m.rms));
    distribution("invalid", data.iter().map(|m| m.invalid as f64));
    distribution("recovering", data.iter().map(|m| m.recovering as f64));
    distribution("longest", data.iter().map(|m| m.longest as f64));
    distribution("rate", data.iter().map(|m| m.rate));
    distribution("crossings", data.iter().map(|m| m.crossings as f64));
    println!();
}
