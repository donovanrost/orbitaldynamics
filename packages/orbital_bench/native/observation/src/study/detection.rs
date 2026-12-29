//! Score the previous physical hold only after the replay caller has responded.
use super::*;
use monitor::Indications;
#[cfg(test)]
use orbital_foundation_rotation::Quaternion;
#[cfg(test)]
use orbital_foundation_rotation::Vector3;

#[derive(Default, Debug, PartialEq)]
pub(super) struct Test {
    episodes: usize,
    one: usize,
    two: usize,
    uncovered: usize,
    cuts: usize,
    pub hits: usize,
    missing: usize,
    entries: usize,
    entry_hits: usize,
    clean: usize,
    false_alarms: usize,
    pub other: usize,
    eligible: usize,
    band: usize,
    band_hits: usize,
    latency: Option<(usize, usize)>,
    first_alarm: u8,
    first_coverage: u8,
}

#[derive(Default, Debug, PartialEq)]
pub(super) struct Detection {
    pub tests: [Test; 5],
    streak: [usize; 4],
    entry: [bool; 4],
    nonzero: bool,
    start: Option<usize>,
    opportunities: usize,
    signatures: [usize; 32],
}

impl Detection {
    pub fn hold(&mut self, i: usize, cut: bool, entry: bool, published: f64) {
        self.streak[i] = if cut { self.streak[i] + 1 } else { 0 };
        self.entry[i] = entry;
        if i == 0 {
            self.nonzero = published != 0.;
        }
    }

    pub fn sample(&mut self, trial: Trial, k: usize, t: &Tick, out: Indications) {
        if k == 0 {
            return;
        }
        let loss = matches!(trial.fault, Fault::Drive(_) | Fault::Rotor(_));
        let active = match trial.fault {
            Fault::Control | Fault::Wide => false,
            Fault::Miss(n) | Fault::Loss(n) => (trial.at..=trial.at + n).contains(&k),
            Fault::Delay(_) | Fault::Clock => (trial.at..=trial.at + 5).contains(&k),
            Fault::Drop => (trial.at..=trial.at + 6).contains(&k),
            _ if loss => k > trial.at,
            _ => k >= trial.at,
        };
        if active && (!loss || self.nonzero) {
            self.start.get_or_insert(if loss { k - 1 } else { k });
            self.opportunities += 1;
            let signature = out
                .alarm
                .iter()
                .enumerate()
                .fold(0, |v, (j, a)| v | (((a & 1) as usize) << j));
            self.signatures[signature] += 1;
            for (j, test) in self.tests.iter_mut().enumerate() {
                if out.alarm[j] & 1 != 0 && test.latency.is_none() {
                    test.latency = Some((k - self.start.unwrap(), self.opportunities));
                }
            }
        }
        for i in 0..4 {
            let bit = 1 << i;
            let band = t.feedback.is_some_and(|f| {
                f.sample == t.now && f.value[i].abs() > CAP && f.value[i].abs() <= CAP + DELTA
            });
            for (j, test) in self.tests.iter_mut().enumerate() {
                let alarm = out.alarm[j] & bit != 0;
                let covered = out.covered[j] & bit != 0;
                assert!(!alarm || covered);
                test.eligible += usize::from(covered);
                if band {
                    test.band += 1;
                    test.band_hits += usize::from(alarm);
                }
                if self.entry[i] {
                    test.entries += 1;
                    test.entry_hits += usize::from(alarm);
                }
                if self.streak[i] == 0 {
                    test.other += usize::from(alarm);
                    if !active && covered {
                        test.clean += 1;
                        test.false_alarms += usize::from(alarm);
                    }
                    continue;
                }
                test.cuts += 1;
                test.hits += usize::from(alarm);
                test.missing += usize::from(!covered);
                match self.streak[i] {
                    1 => {
                        test.episodes += 1;
                        test.one += usize::from(alarm);
                        test.uncovered += usize::from(!covered);
                        test.first_alarm = (test.first_alarm & !bit) | (out.alarm[j] & bit);
                        test.first_coverage = (test.first_coverage & !bit) | (out.covered[j] & bit);
                    }
                    2 => {
                        test.two += usize::from(alarm && test.first_alarm & bit == 0);
                        test.uncovered -= usize::from(covered && test.first_coverage & bit == 0);
                    }
                    _ => {}
                }
            }
        }
    }

    pub fn report(&self, id: &str, seed: u64) {
        for (j, t) in self.tests.iter().enumerate() {
            let (delay, n) = t.latency.unwrap_or((END + 1, END + 1));
            println!(
                "sense {id} {seed} {j} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {delay} {n}",
                t.episodes,
                t.one,
                t.two,
                t.uncovered,
                t.cuts,
                t.hits,
                t.missing,
                t.entries,
                t.entry_hits,
                t.clean,
                t.false_alarms,
                t.other,
                t.eligible,
                t.band,
                t.band_hits
            );
        }
        for (mask, n) in self.signatures.iter().enumerate() {
            if *n > 0 {
                println!("joint {id} {seed} {mask} {n}");
            }
        }
    }
}

#[test]
fn episode_credit_requires_same_wheel_and_timely_cut() {
    let mut d = Detection::default();
    let trial = Trial::default();
    for (k, (cut, covered, alarm)) in [
        (true, 0, 0),
        (true, 15, 2),
        (true, 15, 1),
        (false, 15, 1),
        (true, 0, 0),
        (true, 15, 1),
        (false, 15, 0),
        (true, 0, 0),
    ]
    .into_iter()
    .enumerate()
    {
        d.hold(0, cut, false, 0.);
        let t = tick(
            k + 1,
            control::Estimate {
                attitude: Quaternion([1., 0., 0., 0.]),
                body_rate: Vector3::ZERO,
            },
            [0.; 4],
        );
        d.sample(
            trial,
            k + 1,
            &t,
            Indications {
                covered: [covered; 5],
                alarm: [alarm; 5],
            },
        );
    }
    let s = &d.tests[0];
    assert_eq!((s.episodes, s.one, s.two, s.uncovered), (3, 0, 1, 1));
    assert_eq!((s.cuts, s.hits, s.missing, s.other), (6, 2, 3, 2));
}
