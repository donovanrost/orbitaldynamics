//! Reuse storage only. Every call reconstructs the plant, streams and scorer.
use super::*;

pub(super) struct Probe(Option<Scratch>);

impl Probe {
    pub(super) fn new(arm: &str) -> Self {
        match arm {
            "current" => Self(None),
            "warm" => {
                let mut probe = Self(Some(Scratch::default()));
                let ((r, x), _) =
                    probe.time(Load(45, 70), 12, Trial::default(), Precision::Precise);
                probe.recycle(r, x);
                probe
            }
            _ => panic!("expected current or warm"),
        }
    }
    pub(super) fn arm(&self) -> &'static str {
        if self.0.is_some() { "warm" } else { "current" }
    }
    pub(super) fn time(
        &mut self,
        load: Load,
        seed: u64,
        trial: Trial,
        precision: Precision,
    ) -> ((Recorder, Score), measurement::Sample) {
        match &mut self.0 {
            Some(s) => measurement::measure(|| simulate(load, seed, 8, trial, precision, s)),
            None => measurement::measure(|| run(load, seed, 8, trial, precision)),
        }
    }
    pub(super) fn recycle(&mut self, r: Recorder, mut x: Score) {
        if let Some(s) = &mut self.0 {
            s.buffers.input = r.input;
            s.buffers.output = r.output;
            s.buffers.fixes = r.fixes;
            x.discrete.clear();
            s.discrete = x.discrete;
        }
    }
}

struct CaseSpec<'a> {
    id: &'a str,
    seed: u64,
    precision: Precision,
    load: Load,
    trial: Trial,
}
impl<'a> CaseSpec<'a> {
    fn new(id: &'a str, seed: u64) -> Self {
        assert!(seed < SEEDS);
        let mut parts = id.splitn(3, '-');
        let precision = match parts.next().unwrap() {
            "Precise" => Precision::Precise,
            "Like" => Precision::Like,
            _ => panic!("invalid precision"),
        };
        let load = match parts.next().unwrap() {
            "margin" => Load(45, 70),
            "stop" => Load(60, 80),
            _ => panic!("invalid load"),
        };
        let label = parts.next().unwrap();
        let (_, s) = run(load, seed, 8, Trial::default(), precision);
        let approach = if load.0 == 45 {
            Some(s.approach.unwrap())
        } else {
            None
        };
        let (_, trial) = cells(s.brake, s.peak_tick.max(s.brake + 3), approach)
            .into_iter()
            .find(|(name, _)| name == label)
            .expect("unknown cell");
        Self {
            id,
            seed,
            precision,
            load,
            trial,
        }
    }
    fn sample(&self, probe: &mut Probe, report: bool) {
        let ((r, x), sample) = probe.time(self.load, self.seed, self.trial, self.precision);
        if report {
            sample.report(probe.arm(), self.id, self.seed);
        }
        probe.recycle(r, x);
    }
}

pub(crate) fn isolate() {
    let args: Vec<_> = std::env::args().skip(2).collect();
    match args.as_slice() {
        [] => {
            let mut cases = [
                CaseSpec::new("Precise-margin-bias-5", 12),
                CaseSpec::new("Precise-stop-loss6B", 57),
                CaseSpec::new("Precise-margin-control", 12),
            ];
            let mut arms = [Probe::new("current"), Probe::new("warm")];
            for round in 0..10100 {
                for case in &cases {
                    for probe in &mut arms {
                        case.sample(probe, round >= 100);
                    }
                    arms.reverse();
                }
                cases.rotate_left(1);
            }
        }
        [id, seed, arm, n] => {
            let case = CaseSpec::new(id, seed.parse().unwrap());
            let mut probe = Probe::new(arm);
            for _ in 0..100 {
                case.sample(&mut probe, false);
            }
            for _ in 0..n.parse::<usize>().unwrap() {
                case.sample(&mut probe, true);
            }
        }
        _ => panic!("latency [CELL SEED current|warm COUNT]"),
    }
}

#[test]
fn reused_storage_matches_fresh_across_cases() {
    let mut probe = Probe::new("warm");
    for (id, seed) in [
        ("Precise-margin-bias-5", 12),
        ("Precise-stop-loss6B", 57),
        ("Like-stop-delay3P", 0),
        ("Precise-margin-control", 12),
    ] {
        let case = CaseSpec::new(id, seed);
        let (expected, score) = run(case.load, seed, 8, case.trial, case.precision);
        let ((actual, x), _) = probe.time(case.load, seed, case.trial, case.precision);
        assert_eq!(actual.input, expected.input);
        assert_eq!(actual.output, expected.output);
        assert_eq!(x.discrete, score.discrete);
        assert_eq!(x.detection, score.detection);
        probe.recycle(actual, x);
    }
}
