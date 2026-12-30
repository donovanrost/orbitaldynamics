#![no_std]
#![no_main]
#![deny(unsafe_code)]

use orbital_foundation_rotation::{Quaternion, Vector3};
#[allow(dead_code)]
#[path = "../../../../../crates/orbital_attitude_control/tests/closed_loop/policy.rs"]
mod policy;
#[path = "../../../../../crates/orbital_attitude_control/tests/closed_loop/reader.rs"]
mod reader;
#[allow(unsafe_code)]
mod runtime;
mod stress;
mod words;
use orbital_attitude_control::*;
use runtime::{fail, report};

const LIMIT: Capacity = Capacity {
    wheels: 8,
    curve_points: 16,
};
const TOP: u32 = 0x20010000;
const BUDGET: u32 = 240000; // 25 MHz timer ticks at 32 ns per instruction
struct Case {
    spec: Spec<'static>,
    open: &'static [f64],
    rows: u32,
}
include!(concat!(env!("OUT_DIR"), "/cases.rs"));

fn require<T>(value: Option<T>) -> T {
    match value {
        Some(v) => v,
        None => fail(line!()),
    }
}
fn check(ok: bool, line: u32) {
    if !ok {
        fail(line)
    }
}

use runtime::tick;

#[derive(Default, Clone, Copy)]
struct Output {
    body: Vector3,
    reaction: Vector3,
    requested: [f64; 8],
    limited: [f64; 8],
    clips: [Clips; 8],
    trace: [Option<Envelope>; 8],
}
fn prefix<T>(v: &mut [T], n: usize) -> &mut [T] {
    require(v.get_mut(..n))
}
impl Output {
    fn held(&mut self, n: usize) -> Held<'_> {
        Held {
            command_nm: &mut self.body,
            predicted_reaction_nm: &mut self.reaction,
            requested_nm: prefix(&mut self.requested, n),
            limited_nm: prefix(&mut self.limited, n),
            clips: prefix(&mut self.clips, n),
            trace: Some(prefix(&mut self.trace, n)),
        }
    }
}

// Scan before every repaint so stack used outside measured regions is retained.
#[derive(Default)]
struct Meter {
    total: u32,
    misses: u32,
}
impl Meter {
    #[inline(always)]
    fn measure<T>(&mut self, tag: u8, limit: u32, f: impl FnOnce() -> T) -> (T, bool) {
        self.total = self.total.max(TOP - runtime::bottom());
        let sp = runtime::mark();
        let start = runtime::now();
        let result = core::hint::black_box(f());
        let end = runtime::now();
        let used = sp - runtime::bottom();
        let elapsed = start.wrapping_sub(end) & 0xffffff;
        let late = elapsed > limit;
        self.misses += late as u32;
        report(tag, elapsed, used, TOP - sp);
        (result, late)
    }
}

struct Tape(&'static [u8]);
impl Tape {
    fn word(&mut self) -> u64 {
        let (w, rest) = require(self.0.split_first_chunk());
        self.0 = rest;
        u64::from_le_bytes(*w)
    }
    fn vector<const N: usize>(&mut self) -> [f64; N] {
        core::array::from_fn(|_| f64::from_bits(self.word()))
    }
}

fn compare(case: u32, row: u32, mut read: impl FnMut() -> u64) -> impl FnMut(u64) {
    let mut index = 0;
    move |actual| {
        let expected = read();
        if expected != actual {
            report(b'X', case, row, index);
            report(b'E', (expected >> 32) as u32, expected as u32, 0);
            report(b'A', (actual >> 32) as u32, actual as u32, 0);
            runtime::exit(1)
        }
        index += 1;
    }
}

#[inline(never)]
fn ground(m: &mut Meter, t: &mut Tape, case: &Case, id: u32) {
    let cfg = require(runtime::configure(case.spec, LIMIT).ok());
    let n = case.spec.vehicle.wheels.len();
    let mut out = Output::default();
    let mut stage = [Staged::default(); 8];
    for row in 0..case.rows {
        let [elapsed_s, hold_s] = t.vector();
        let estimate = Estimate {
            attitude: Quaternion(t.vector()),
            body_rate: Vector3(t.vector()),
        };
        let mut feedback = [0.; 8];
        let h = prefix(&mut feedback, n);
        for x in h.iter_mut() {
            *x = f64::from_bits(t.word());
        }
        let reference;
        let demand = if case.open.is_empty() {
            reference = decode_reference(t.vector::<10>());
            Demand::Track(&reference)
        } else {
            Demand::OpenLoop(case.open)
        };
        let held = out.held(n);
        let scratch = prefix(&mut stage, n);
        let (result, late) = m.measure(if case.rows == 301 { b'A' } else { b'G' }, BUDGET, || {
            tick(
                &cfg,
                &estimate,
                demand,
                h,
                Interval { elapsed_s, hold_s },
                held,
                scratch,
            )
        });
        check(!late, line!());
        words::outputs(
            out.held(n),
            Some(require(result.ok())),
            compare(id, row, || t.word()),
        );
    }
}

#[inline(never)]
fn deliver(
    caller: &mut policy::Caller,
    cfg: &Config,
    input: &policy::Input,
    command: &mut policy::Command,
    stage: &mut [Staged],
) -> Result<policy::Decision, TickError> {
    caller.tick(cfg, input, command, stage)
}

#[inline(never)]
fn inbox(m: &mut Meter, t: &mut Tape) {
    let cfg = require(Config::new(require(CASES.last()).spec, LIMIT).ok());
    let mut caller = policy::Caller::default();
    let mut command = policy::Command::default();
    let mut stage = [Staged::default(); policy::N];
    for row in 0..81 {
        let mut buffer = [0; 80];
        let words = prefix(&mut buffer, t.word() as usize);
        for w in words.iter_mut() {
            *w = t.word();
        }
        let mut reader = reader::Reader(words);
        let input = require(reader.input());
        let (result, late) = m.measure(b'I', BUDGET, || {
            deliver(&mut caller, &cfg, &input, &mut command, &mut stage)
        });
        check(!late, line!());
        let d = require(result.ok());
        {
            let mut emit = compare(CASES.len() as u32, row, || require(reader.take()));
            emit(d.mode as u64);
            emit(d.causes as u64);
            emit(d.discarded as u64);
            words::outputs(command.storage(), d.observation, emit);
        }
        check(reader.0.is_empty(), line!());
    }
}

fn replay() -> ! {
    runtime::init();
    runtime::calibration();
    check(
        (core::hint::black_box(f64::MIN_POSITIVE) * 0.5).to_bits() == 1 << 51,
        line!(),
    );
    let mut m = Meter::default();
    let mut tape = Tape(include_bytes!(concat!(env!("OUT_DIR"), "/tape")));
    for (i, c) in CASES.iter().enumerate() {
        ground(&mut m, &mut tape, c, i as u32);
    }
    inbox(&mut m, &mut tape);
    check(tape.0.is_empty(), line!());
    stress::run(&mut m);
    report(
        b'Z',
        m.total.max(TOP - runtime::bottom()),
        m.misses,
        core::mem::size_of::<policy::Caller>() as u32,
    );
    runtime::exit(0)
}
