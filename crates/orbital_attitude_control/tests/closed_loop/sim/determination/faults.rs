//! Paired scorer. Nothing here is passed back to the estimator.
use super::*;
use orbital_foundation_rotation::Vector3;

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Check {
    Baseline,
    Momentum,
    Dual,
    Stress,
}
use Check::*;
impl Check {
    pub(super) fn monitor(self, cfg: &Config) -> Option<Monitor> {
        match self {
            Baseline => None,
            Momentum => Some(Monitor::wheels(cfg, Vector3([1.; 3]))),
            Stress => Some(Monitor::wheels(cfg, Vector3([1.05, 0.95, 1.05]))),
            Dual => Some(Monitor::default()),
        }
    }
}

#[derive(Default, Debug)]
pub(super) struct Record {
    onset: usize,
    alarms: usize,
    first_alarm: Option<usize>,
    resumed: bool,
    delay: Option<usize>,
    gate: Option<usize>,
    gross: Option<usize>,
    sum: f64,
    count: usize,
    exposed: usize,
    inaccurate: usize,
    first_bad: Option<usize>,
    recovered_misses: usize,
    pub(super) stops: usize,
    trace: Vec<u64>,
    active: Vec<bool>,
}

impl Record {
    pub(super) fn observe(&mut self, k: usize, begin: usize, e: monitor::Evidence) {
        self.onset = begin;
        self.sum += e.sum;
        self.count += e.count;
        if e.alarm {
            self.alarms += 1;
            self.resumed = false;
            self.first_alarm.get_or_insert(k);
            if k >= begin {
                self.delay.get_or_insert(k - begin);
            }
        }
    }
    pub(super) fn innovation(&mut self, delay: usize, o: &Output) {
        if matches!(o.event, Event::Gated | Event::Restart) {
            self.gate.get_or_insert(delay);
        }
        if o.nis.is_some_and(|n| n > monitor::LIMIT) {
            self.gross.get_or_insert(delay);
        }
    }
    pub(super) fn knowledge(&mut self, k: usize, gap: bool, err: f64, bound: u64) {
        self.exposed += usize::from(gap);
        self.recovered_misses += usize::from(!gap && err * 1e6 > bound as f64);
        if err > 0.05 {
            self.inaccurate += 1;
            self.first_bad.get_or_insert(k);
        }
    }
    pub(super) fn output(&mut self, o: &Output, s: &State) {
        self.trace.extend([
            o.event as u64,
            o.bound_udeg,
            o.nis.map_or(u64::MAX, f64::to_bits),
        ]);
        self.trace.extend(
            s.q.0
                .into_iter()
                .chain(s.bias.0)
                .chain(s.p.into_iter().flatten())
                .map(f64::to_bits),
        );
    }
    pub(super) fn tick(&mut self, p: Plant, row: Row) {
        self.trace.extend(
            p.q.0
                .into_iter()
                .chain(p.rate.0)
                .chain(p.h)
                .map(f64::to_bits),
        );
        self.trace.extend(crate::replay::words(&row));
        if row.input.hold > 0 {
            let active = row.decision.mode == Mode::Active;
            self.resumed |= active;
            self.active.push(active);
        }
    }
}

#[test]
fn exact_replay() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for cell in [Reset, Step, Persistent(0.001)] {
        let run = |check| {
            simulate::<true, true>(&cfg, Scenario::default().seed, Mekf, cell, check).record
        };
        for check in [Momentum, Dual] {
            let a = run(check);
            let b = run(if cell == Reset { Baseline } else { check });
            assert!(a.trace == b.trace);
            if cell != Reset {
                assert_eq!(a.delay, Some(0));
                assert_eq!(a.exposed, 0);
            }
        }
    }
}

#[test]
#[ignore = "one-hour second-gyro comparison"]
fn long_exposure() {
    let mut alarms = 0;
    let mut first = None;
    for seed in seeds() {
        let mut src = Source::new(seed);
        let mut unit = Second::new(&mut src);
        let mut monitor = Monitor::default();
        let mut filter = Filter::default();
        for k in 0..=3600 {
            let r = Motion::Constant(0.001).at(k as u64 * T);
            let mut p = src.packet(
                k,
                r.attitude,
                r.rate_inertial_rad_s.vector(),
                r.rate_inertial_rad_s.vector(),
                1.,
            );
            if matches!(k,200..=209|600..=659|1500..=1799) {
                p.tracker = None;
            }
            let pair = unit.pair(
                &p,
                r.rate_inertial_rad_s.vector(),
                r.rate_inertial_rad_s.vector(),
                0.,
            );
            if monitor.tick(&mut filter, p, pair, None).1.alarm {
                alarms += 1;
                first.get_or_insert((seed, k));
            }
        }
    }
    println!("Dual open alarms {alarms} first {first:?}");
}

#[test]
#[ignore = "release gyro comparison"]
fn study() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for cell in NOMINAL.into_iter().chain([
        Loss,
        Step,
        Persistent(0.001),
        DelayedStep,
        DelayedPersistent,
        Persistent(3e-5),
        Persistent(1e-4),
        Persistent(3e-4),
        NoGap,
        Secondary,
        Common,
    ]) {
        let checks: &[Check] = match cell {
            Loss => &[Baseline],
            DelayedStep | DelayedPersistent => &[Momentum, Dual],
            Secondary | Common => &[Dual],
            Persistent(x) if x != 0.001 => &[Baseline, Momentum, Dual],
            NoGap => &[Baseline, Momentum, Dual],
            _ => &[Baseline, Momentum, Dual, Stress],
        };
        let nominal = NOMINAL.contains(&cell);
        let mut rows: Vec<Vec<Metrics>> = checks.iter().map(|_| Vec::new()).collect();
        let mut extra = vec![0; checks.len()];
        let mut different = vec![0; checks.len()];
        for seed in seeds() {
            let mut reference = Record::default();
            for (i, &check) in checks.iter().enumerate() {
                let mut m = if nominal {
                    simulate::<true, true>(&cfg, seed, Mekf, cell, check)
                } else {
                    simulate::<true, false>(&cfg, seed, Mekf, cell, check)
                };
                if nominal {
                    let trace = std::mem::take(&mut m.record.trace);
                    let active = std::mem::take(&mut m.record.active);
                    if check == Baseline {
                        reference.trace = trace;
                        reference.active = active;
                    } else {
                        different[i] += usize::from(trace != reference.trace);
                        extra[i] += reference
                            .active
                            .iter()
                            .zip(active)
                            .filter(|(a, b)| **a && !b)
                            .count();
                    }
                }
                rows[i].push(m);
            }
        }
        for (i, &check) in checks.iter().enumerate() {
            let r = &rows[i];
            let total = |f: fn(&Record) -> usize| r.iter().map(|m| f(&m.record)).sum::<usize>();
            let first = |f: fn(&Metrics) -> Option<usize>| {
                seeds().zip(r).find_map(|(s, m)| f(m).map(|k| (s, k)))
            };
            let count = total(|a| a.count);
            let scale =
                (count > 0).then(|| r.iter().map(|m| m.record.sum).sum::<f64>() / count as f64);
            let immediate = r.iter().filter(|m| m.record.delay == Some(0)).count();
            let late = first(|m| (m.record.delay != Some(0)).then_some(m.record.onset));
            println!(
                "cell {cell:?} {check:?} alarms {} first {:?} extra {} different {} scale {scale:.6?}",
                total(|a|a.alarms),first(|m|m.record.first_alarm),extra[i],different[i]
            );
            if !nominal && check != Baseline {
                println!("onset {immediate} first late/missed {late:?}");
            }
            if nominal && check == Stress {
                let affected = r.iter().filter(|m| m.record.alarms > 0);
                println!(
                    "active after last alarm {}/{}",
                    affected.clone().filter(|m| m.record.resumed).count(),
                    affected.count()
                );
            }
            if nominal && check != Stress {
                continue;
            }
            let dist = |f: fn(&Metrics) -> f64| ranks(&mut r.iter().map(f).collect::<Vec<_>>());
            let times = |f: fn(&Metrics) -> Option<usize>| {
                let mut v: Vec<_> = r
                    .iter()
                    .map(|m| f(m).map_or(f64::INFINITY, |k| k as f64))
                    .collect();
                (ranks(&mut v), v.iter().filter(|x| x.is_infinite()).count())
            };
            let pass = r.iter().filter(|m| m.peak <= 0.05).count();
            let margin = r.iter().map(|m| m.margin).fold(f64::INFINITY, f64::min);
            let clips: usize = r.iter().flat_map(|m| m.clips).sum();
            println!(
                "delay {:?} gate {:?} gross {:?} valid {:?} active {:?} exposed {} bad {} first-bad {:?} radius {}/{}",
                times(|m|m.record.delay),times(|m|m.record.gate),times(|m|m.record.gross),times(|m|m.reacquire),times(|m|m.resume),total(|a|a.exposed),total(|a|a.inaccurate),first(|m|m.record.first_bad),r.iter().map(|m|m.gap_misses).sum::<usize>(),total(|a|a.recovered_misses));
            println!(
                "peak {:?} rms {:?} pass {pass} {:?} first {:?} margin {margin} stops {} clips {clips}",
                dist(|m|m.peak),dist(|m|m.rms),stats::wilson(pass),first(|m|m.first),total(|a|a.stops)
            );
        }
    }
}
