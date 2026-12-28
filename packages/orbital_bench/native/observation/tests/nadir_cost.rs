//! Single-threaded host probe. Count allocations only inside the portable walk.
#[allow(dead_code)]
#[path = "../src/tape.rs"]
mod tape;
use orbital_bench_observation::*;
#[path = "support/cost.rs"]
mod cost;
use cost::{CALLS, median};
use std::{hint::black_box, sync::atomic::Ordering::Relaxed};
use tape::*;

use std::time::Instant;

#[cfg(feature = "recording-latency")]
#[path = "../src/usage.rs"]
mod usage;

fn main() {
    let base = Tape::decode(include_bytes!("../fixtures/input.bin"), Case::Nominal).unwrap();
    let mut t = Tape::decode(include_bytes!("../fixtures/input.bin"), Case::Nominal).unwrap();
    let plan = include_bytes!("../fixtures/nadir_plan.bin");
    t.frames = [
        plan[8..8 + shadow::SIZE].try_into().unwrap(),
        plan[8 + shadow::SIZE..].try_into().unwrap(),
    ];
    let mut late = None;
    if let Some(path) = std::env::var_os("NADIR_INPUT") {
        let path = std::path::PathBuf::from(path);
        let bytes = std::fs::read(path.with_file_name("nadir-7.in")).unwrap();
        assert!(bytes.starts_with(MOVING) && bytes[MOVING.len()] == moving::Case::Late as u8);
        late = Some(Tape::decode(&bytes[MOVING.len() + 1..], Case::Nominal).unwrap());
        let bytes = std::fs::read(path).unwrap();
        assert!(bytes.starts_with(MOVING) && bytes[MOVING.len()] == 0);
        t = Tape::decode(&bytes[MOVING.len() + 1..], Case::Nominal).unwrap();
    }
    nadir(&t, late.as_ref().unwrap_or(&t), || {
        black_box(&base)
            .walk(|_, o| {
                black_box(o);
            })
            .unwrap()
    });
}

fn nadir(early: &Tape, t: &Tape, baseline: impl Fn() + Copy) {
    let control = || {
        moving_walk(black_box(early), moving::Case::Nominal, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let walk = || {
        moving_walk(black_box(t), moving::Case::Late, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let storage = size_of::<moving::Walk<Host>>()
        + 2 * size_of::<Tick>()
        + size_of::<nav::Fix>()
        + 2 * size_of::<shadow::Frame>()
        + size_of::<shadow::Prepared>()
        + size_of::<moving::Sample>();
    let before = CALLS.load(Relaxed);
    walk();
    assert_eq!(before, CALLS.load(Relaxed));
    assert!(storage <= 16384);
    println!(
        "moving state {}, inclusive {storage}, zero allocations",
        size_of::<moving::Walk<Host>>()
    );
    let mut sim = moving::Walk::<Host>::new(&t.prior, moving::Case::Late).unwrap();
    for k in 0..=360 {
        sim.step(&t.ticks[k], t.fix(k).as_ref(), None).unwrap();
    }
    let nav = sim.navigator();
    let query = || {
        for k in 1..=10 {
            black_box(
                nav.kinematics(black_box(t.prior.tag + ((360 + k) * SECOND) as i64))
                    .unwrap(),
            );
        }
    };
    let reference = || {
        for k in 1..=10 {
            black_box(
                sim.plan()
                    .reference(nav, black_box((360 + k) * SECOND))
                    .unwrap(),
            );
        }
    };
    if cfg!(debug_assertions) || std::env::var_os("NADIR_INPUT").is_none() {
        return;
    }
    field_cost(t, baseline);
    for _ in 0..100 {
        walk();
        control();
        baseline();
        query();
        reference();
    }
    for round in 0..7 {
        let (fixed, early_ns, moving) = if round % 2 == 0 {
            (median(baseline), median(control), median(walk))
        } else {
            let m = median(walk);
            let e = median(control);
            (median(baseline), e, m)
        };
        let mut times = [0; 128];
        for ns in &mut times {
            let mut w = moving::Walk::<Host>::new(&t.prior, moving::Case::Late).unwrap();
            for k in 0..360 {
                w.step(&t.ticks[k], t.fix(k).as_ref(), None).unwrap();
            }
            let mut f = t.frames[1];
            let fix = t.fix(360);
            let start = Instant::now();
            let s = black_box(w.step(&t.ticks[360], fix.as_ref(), Some(&mut f)).unwrap());
            *ns = start.elapsed().as_nanos();
            assert!(s.evidence.is_some());
        }
        times.sort_unstable();
        println!(
            "moving fixed/early/late {:.2}/{:.2}/{:.2} ns/tick, query/query+guidance {:.2}/{:.2} ns, assessment tick {} ns",
            fixed as f64 / 371.,
            early_ns as f64 / 371.,
            moving as f64 / 371.,
            median(query) as f64 / 10.,
            median(reference) as f64 / 10.,
            times[64]
        );
        assert!(moving <= fixed + 500 * 371);
    }
}

fn field_cost(t: &Tape, fixed: impl Fn() + Copy) {
    use nav::{
        correlated::{Augmented, Workspace},
        gravity::{Cache, Term},
    };
    type Filter<'a> = Augmented<Host, Cache<'a>>;
    let path = std::path::PathBuf::from(std::env::var_os("NADIR_INPUT").unwrap());
    let input = std::fs::read(path.with_file_name("nadir-17.in")).unwrap();
    let mut terms = [Term::default(); TERMS];
    let baseline = FieldTape::decode(&input, &mut terms).unwrap();
    let mut other = [Term::default(); TERMS];
    let profile = std::env::var_os("DISTURBED_RECORDINGS");
    let candidate_input =
        profile.map(|p| std::fs::read(std::path::PathBuf::from(p).join("nadir-30.in")).unwrap());
    let g = FieldTape::decode(candidate_input.as_deref().unwrap_or(&input), &mut other).unwrap();
    let original = || {
        let mut w = black_box(&baseline).start().unwrap();
        baseline
            .drive(&mut w, |s| {
                black_box(s);
            })
            .unwrap()
    };
    let k0 = || {
        moving_walk(black_box(t), moving::Case::Late, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let walk = || {
        let mut w = black_box(&g).start().unwrap();
        g.drive(&mut w, |s| {
            black_box(s);
        })
        .unwrap()
    };
    let state = size_of::<moving::FieldWalk<Host>>();
    let storage = state
        + 2 * size_of::<Tick>()
        + size_of::<nav::State>()
        + 2 * size_of::<shadow::Frame>()
        + size_of::<shadow::Prepared>()
        + size_of::<moving::Sample>();
    let before = CALLS.load(Relaxed);
    walk();
    assert_eq!(before, CALLS.load(Relaxed));
    assert!(
        storage <= 16384
            && g.field.bytes() <= 8192
            && size_of::<Filter>() <= 1024
            && size_of::<Workspace>() <= 4096
    );
    println!(
        "G state {state} inclusive {storage} field {} persistent {} scratch {} zero allocations",
        g.field.bytes(),
        size_of::<Filter>(),
        size_of::<Workspace>()
    );
    if candidate_input.is_some() {
        for _ in 0..100 {
            original();
            walk();
        }
        let mut differences = [0i128; 7];
        for (i, d) in differences.iter_mut().enumerate() {
            let (old, new) = if i % 2 == 0 {
                (median(original), median(walk))
            } else {
                let n = median(walk);
                (median(original), n)
            };
            *d = new as i128 - old as i128;
            println!(
                "paired G/disturbed {:.2} {:.2} ns/tick",
                old as f64 / 371.,
                new as f64 / 371.
            );
        }
        differences.sort_unstable();
        assert!(differences[3] <= 25 * 371);
    }
    let mut sim = g.start().unwrap();
    let mut filter = Filter::configured(
        g.tape.prior.tag,
        g.tape.prior.state,
        g.model,
        true,
        Cache::new(&g.field),
    )
    .unwrap();
    let mut scratch = Workspace::default();
    for k in 0..=360 {
        sim.step(&g.tape.ticks[k], g.measurement(k), None).unwrap();
        if k != 0 && k % 60 == 0 && k < 360 {
            filter.step(
                g.tape.prior.tag + (k as i64) * SECOND as i64,
                g.measurement(k),
                &mut scratch,
            );
        }
    }
    let mut tick = g.tape.ticks[360];
    tick.reference = sim.plan().reference(sim.navigator(), tick.now).unwrap();
    let preflight = || {
        black_box(
            sim.evidence(black_box(&tick), black_box(&g.tape.frames[1]))
                .unwrap(),
        );
    };
    let mixed = |guide: bool| {
        for j in 0..60 {
            let now = black_box((300 + j) * SECOND);
            if guide {
                black_box(sim.plan().reference(filter.navigator(), now).unwrap());
            } else {
                black_box(
                    filter
                        .navigator()
                        .kinematics(g.tape.prior.tag + now as i64)
                        .unwrap(),
                );
            }
        }
    };
    let minute = |fix: Option<&nav::State>, scratch: &mut Workspace| {
        let mut n = black_box(filter);
        black_box(n.step(g.tape.prior.tag + 6 * nav::MINUTE, black_box(fix), scratch));
        black_box(n);
    };
    for _ in 0..100 {
        walk();
        fixed();
        k0();
        preflight();
        mixed(true);
        mixed(false);
    }
    for round in 0..7 {
        let (base, late, candidate) = if round % 2 == 0 {
            (median(fixed), median(k0), median(walk))
        } else {
            let m = median(walk);
            let l = median(k0);
            (median(fixed), l, m)
        };
        let mut times = [0; 128];
        for sample in &mut times {
            let mut w = g.start().unwrap();
            for k in 0..360 {
                w.step(&g.tape.ticks[k], g.measurement(k), None).unwrap();
            }
            let mut f = g.tape.frames[1];
            #[cfg(feature = "recording-latency")]
            let before = usage::usage();
            let start = Instant::now();
            let s = black_box(
                w.step(&g.tape.ticks[360], g.measurement(360), Some(&mut f))
                    .unwrap(),
            );
            *sample = start.elapsed().as_nanos();
            #[cfg(feature = "recording-latency")]
            {
                let counters = usage::delta(before, usage::usage());
                if *sample > 20000 {
                    eprintln!("assessment miss {round} {sample} ns {counters:?}");
                }
            }
            assert!(s.evidence.is_some());
        }
        times.sort_unstable();
        let evidence = median(preflight);
        let query = median(|| mixed(false));
        let reference = median(|| mixed(true));
        let predict = median(|| minute(None, &mut scratch));
        let correct = median(|| minute(g.measurement(360), &mut scratch));
        let combined = median(|| {
            mixed(false);
            minute(g.measurement(360), &mut scratch)
        });
        println!(
            "fixed/L/G {:.2} {:.2} {:.2} query/guided {:.2} {:.2} predict/correct {predict} {correct} combined {:.2} preflight {evidence} tick median/max {} {}",
            base as f64 / 371.,
            late as f64 / 371.,
            candidate as f64 / 371.,
            query as f64 / 60.,
            reference as f64 / 60.,
            combined as f64 / 60.,
            times[64],
            times[127]
        );
        assert!(candidate <= base + 500 * 371 && evidence <= 5000 && times[64] <= 20000);
    }
}
