use super::*;

#[derive(Default, Debug)]
pub(super) struct Score {
    pub detection: Detection,
    pub approach: Option<usize>,
    pub brake: usize,
    pub peak_tick: usize,
    pub peak: f64,
    pub stops: usize,
    pub settle: usize,
    pub nominal: bool,
    pub drift: f64,
    pub first: Option<(f64, usize)>,
    pub suppressed: usize,
    pub recovering: usize,
    pub longest: usize,
    pub bad: usize,
    pub stale: usize,
    pub parked: usize,
    pub exposed: usize,
    pub max_error: f64,
    pub min_headroom: f64,
    pub exceeds_headroom: usize,
    pub false_resume: usize,
    pub decision: f64,
    pub collection: f64,
    pub squares: f64,
    pub execute: bool,
    pub truncated: usize,
    pub detected: usize,
    pub normal: usize,
    pub alarms: usize,
    pub missing: usize,
    pub missed_truncations: usize,
    pub excess: usize,
    pub discrete: Vec<(Mode, Delivery, [u8; 4], Option<Outcome>)>,
}

#[derive(Default)]
pub(super) struct Audit {
    selected: Option<Feedback>,
    last_bad: Option<usize>,
    interruption: usize,
    previous: Option<([f64; 4], [f64; 4], [bool; 4])>,
}

fn flag(old: f64, new: f64, impulse: f64) -> bool {
    (new - old - impulse).abs() > 2. * DELTA + 1e-15
}

impl Audit {
    // Reconstruct from the inbox and the index of the last unusable tick.
    // All study cells acquire on the first tick. No recovery state is read.
    pub fn check(
        &mut self,
        score: &mut Score,
        k: usize,
        p: Plant,
        t: &Tick,
        o: &Output,
        gain: f64,
    ) -> [f64; 4] {
        let d = o.delivery;
        let current = t.feedback.filter(|m| m.sample == t.now);
        let discarded = t
            .feedback
            .is_some_and(|f| f.sample > f.arrival || f.arrival > t.now);
        if let Some(f) = t.feedback.filter(|_| !discarded) {
            assert!(self.selected.is_none_or(|m| m.sample < f.sample));
            self.selected = Some(f);
            score.excess += usize::from(f.value.iter().any(|x| x.abs() > CAP));
        }
        let f = self.selected.unwrap();
        let age = t.now - f.sample;
        let bad = f.value.iter().any(|x| !x.is_finite() || x.abs() > CAP);
        let cause = if discarded { CLOCK } else { 0 }
            | if age > 2 * SECOND { OLD } else { 0 }
            | if bad { BAD } else { 0 };
        if cause != 0 {
            self.last_bad = Some(k);
        }
        let remaining = self.last_bad.map_or(0, |j| 2usize.saturating_sub(k - j));
        let mode = match remaining {
            2 => Mode::Suppressed,
            1 => Mode::Recovering,
            _ if k == END => Mode::Terminal,
            _ => Mode::Active,
        };
        assert_eq!(o.mode, mode);
        assert_eq!(
            d,
            Delivery {
                cause,
                selected: Some((f.sample, age)),
                discarded,
                remaining: remaining as u8,
                missed: t.missed
            }
        );
        if remaining != 0 {
            assert_eq!(o.command.limited, [0.; 4]);
        }
        let clips = o
            .command
            .clips
            .map(|x| x.rating as u8 + 2 * x.envelope as u8 + 4 * x.momentum as u8);
        score.discrete.push((
            mode,
            d,
            clips,
            o.assessment.as_ref().map(|(_, a)| a.outcome),
        ));
        // Residual uses two current inboxes and published impulse only.
        // Ground truth labels the previous interval after classification.
        if let (Some((old, u, truncated)), Some(new)) = (self.previous, current) {
            for i in 0..4 {
                let alarm = usize::from(flag(old[i], new.value[i], u[i]));
                if truncated[i] {
                    score.truncated += 1;
                    score.detected += alarm;
                } else {
                    score.normal += 1;
                    score.alarms += alarm;
                }
            }
        }
        let published = if t.missed || k == END {
            [0.; 4]
        } else {
            o.command.limited
        };
        if k == END {
            return published;
        }
        let truncated = from_fn(|i| (p.h[i] + published[i]).abs() > CAP + 1e-15);
        let mut actual = truncated;
        actual[0] = (p.h[0] + published[0] * gain).abs() > CAP + 1e-15;
        self.previous = current.map(|m| (m.value, published, actual));
        if remaining != 0 {
            score.suppressed += usize::from(remaining == 2);
            score.recovering += usize::from(remaining == 1);
            score.parked += usize::from(remaining == 2 && p.h.iter().any(|x| x.abs() == CAP));
            score.bad += usize::from(cause & BAD != 0);
            score.stale += usize::from(cause & OLD != 0);
            self.interruption += 1;
            score.longest = score.longest.max(self.interruption);
        } else {
            let exposed = truncated.contains(&true)
                || (0..4).any(|i| (f.value[i] - p.h[i]).abs() > DELTA + 1e-15);
            if exposed {
                score.exposed += 1;
                for (measured, actual) in f.value.into_iter().zip(p.h) {
                    let error = (measured - actual).abs();
                    let headroom = CAP - actual.abs();
                    score.max_error = score.max_error.max(error);
                    score.min_headroom = score.min_headroom.min(headroom);
                    score.exceeds_headroom += usize::from(error > headroom);
                }
                score.false_resume += usize::from(self.interruption != 0);
            }
            self.interruption = 0;
        }
        published
    }
}

#[test]
fn residual_controls() {
    // Either a parked wheel or a half-band bias on a stationary wheel.
    let measured = CAP - DELTA / 2.;
    let pair = [measured + DELTA / 2., CAP];
    assert_eq!(pair[0], pair[1]);
    assert!(!flag(pair[0], pair[1], 0.));
    assert!(!flag(CAP, CAP, DELTA));
    assert!(flag(0., 3. * DELTA, 0.));
}
