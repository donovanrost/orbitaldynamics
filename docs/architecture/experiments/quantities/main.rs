//! Compare conversion costs with caller-provided storage, then export
//! wire fixtures for the existing ground binding.
mod gravity;
mod physics;
use orbital_resources_projection::{Error, Initial, Projection, Row, Step};
use quantity_study::*;
use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::Instant;

static ALLOCS: AtomicUsize = AtomicUsize::new(0);
struct Count;
#[global_allocator]
static ALLOCATOR: Count = Count;
// SAFETY: forward requests unchanged to System in this single-threaded program.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        unsafe { System.dealloc(p, layout) }
    }
}

type Input = [f64; 3];
type Packed = [u8; 24];

fn pack<T: Copy>(input: &[T], output: &mut [Packed], convert: impl Fn(T) -> Input) {
    assert_eq!(input.len(), output.len());
    for (&values, dst) in input.iter().zip(output) {
        *dst = convert(values)
            .map(f64::to_ne_bytes)
            .as_flattened()
            .try_into()
            .unwrap();
    }
}

fn time(name: &str, n: usize, mut f: impl FnMut()) {
    const RUNS: usize = 2000;
    for _ in 0..100 {
        f();
    }
    let mut samples = [0.; 9];
    let before = ALLOCS.load(Relaxed);
    for s in &mut samples {
        let start = Instant::now();
        for _ in 0..RUNS {
            f();
        }
        *s = start.elapsed().as_secs_f64() * 1e9 / RUNS as f64;
    }
    assert_eq!(before, ALLOCS.load(Relaxed));
    samples.sort_by(f64::total_cmp);
    println!(
        "{n} {name} median {:.1} ns/batch [{:.1}, {:.1}]",
        samples[4], samples[0], samples[8]
    );
}

fn measure(name: &str, input: &[Input], convert: impl Fn(Input) -> Input) {
    let mut out = [[0; 24]; 257];
    let dst = &mut out[..input.len()];
    time(name, input.len(), || {
        pack(black_box(input), dst, &convert);
        black_box(&*dst);
    });
    let mut changes = [0; 3];
    for (&values, packed) in input.iter().zip(dst) {
        for (i, bytes) in packed.as_chunks::<8>().0.iter().enumerate() {
            changes[i] += usize::from(values[i].to_ne_bytes() != *bytes);
        }
    }
    println!("{name} changed fields {changes:?}");
    if name == "canonical" || name == "direct" {
        assert_eq!(changes, [0; 3]);
    }
}

fn initial() -> Initial {
    Initial {
        storage_used_mb: Some(103.),
        storage_capacity_mb: Some(100.),
        battery_used_wh: Some(9.),
        battery_capacity_wh: Some(10.),
        downlink_capacity_mb: None,
    }
}

fn direct(row: &[u8; 24]) -> Result<Step, Error> {
    let fields = row.as_chunks::<8>().0;
    Ok(Step {
        produced_mb: f64::from_ne_bytes(fields[0]),
        offered_mb: f64::from_ne_bytes(fields[1]),
        battery_delta_wh: f64::from_ne_bytes(fields[2]),
    })
}

fn replay(
    rows: &[Packed],
    decode: impl Fn(&Packed) -> Result<Step, Error>,
    mut emit: impl FnMut(Row),
) -> Result<Option<f64>, (usize, Error)> {
    let mut state = Projection::new(initial()).unwrap();
    for (i, row) in rows.iter().enumerate() {
        let result = decode(row).and_then(|step| state.advance(step));
        emit(result.map_err(|e| (i, e))?);
    }
    Ok(state.overflow_mb())
}

fn columns(r: Row) -> [f64; 13] {
    [
        r.storage_used_mb.unwrap_or(-1.),
        r.available_mb.unwrap_or(-1.),
        r.delivered_mb,
        r.overflow_mb.unwrap_or(-1.),
        r.unused_mb,
        r.storage_delta_mb,
        r.storage_margin.unwrap_or(-1.),
        r.downlink_used_mb,
        r.downlink_margin.unwrap_or(-1.),
        r.shortfall_mb.unwrap_or(-1.),
        r.battery_used_wh.unwrap_or(-1.),
        r.state_of_charge.unwrap_or(-1.),
        r.overuse_wh.unwrap_or(-1.),
    ]
}

fn canonical(input: Input) -> Input {
    Change::checked(input).unwrap().fields()
}

fn fixture(name: &str, input: &[Input], failure: Option<usize>) {
    let mut wire = [[0; 24]; 257];
    let rows = &mut wire[..input.len()];
    if failure.is_some() {
        // Simulate untrusted wire input. Eager validation would mask the first error.
        pack(input, rows, |x| x);
    } else {
        pack(input, rows, canonical);
    }
    let mut output = Vec::new();
    let result = replay(rows, Change::decode, |r| {
        output.extend(columns(r).into_iter().flat_map(f64::to_ne_bytes))
    });
    if let Some(index) = failure {
        assert_eq!(result, Err((index, Error::NonFinite)));
        assert_eq!(output.len(), index * 104);
    } else {
        let total = result.unwrap().unwrap();
        if input.is_empty() {
            assert_eq!(total, 3.);
        }
        output.extend(total.to_ne_bytes());
    }
    std::fs::write(format!("{name}.in"), rows.as_flattened()).unwrap();
    std::fs::write(format!("{name}.out"), output).unwrap();
}

fn controls() {
    assert_eq!(size_of::<Change>(), 24);
    assert_eq!(size_of::<Step>(), 24);
    assert_eq!(size_of::<uom::si::f64::Energy>(), 8);
    assert_eq!(size_of::<quantity::Energy>(), 8);
    let c = Change {
        produced: ProducedMb::from_bits(8_000_000.).unwrap(),
        offered: OfferedMb::from_mb(3.).unwrap(),
        delta: DeltaWh::from_wh(-1.).unwrap(),
    };
    assert_eq!(c.fields(), [1., 3., -1.]);
    assert_eq!(
        canonical([-0., 0., -0.]).map(f64::to_bits),
        [(-0_f64).to_bits(), 0, (-0_f64).to_bits()]
    );
    let valid = [1., 3., -1.];
    for (bad, error) in [
        ([-1., 0., 0.], Error::Negative),
        ([0., -1., 0.], Error::Negative),
        ([f64::INFINITY, 0., 0.], Error::NonFinite),
        ([0., 0., f64::NAN], Error::NonFinite),
        ([-1., f64::INFINITY, 0.], Error::Negative),
    ] {
        let mut wire = [[0; 24]; 2];
        pack(&[bad, valid], &mut wire, |v| v);
        for decode in [direct, Change::decode] {
            assert_eq!(replay(&wire, decode, |_| panic!()), Err((0, error)));
        }
    }
    let mut pair = [[0; 24]; 2];
    pack(&[valid, [3., 1., -1.]], &mut pair, canonical);
    let delivered = pair.map(|row| {
        Projection::new(initial())
            .unwrap()
            .advance(Change::decode(&row).unwrap())
            .unwrap()
            .delivered_mb
    });
    assert_eq!(delivered, [3., 1.]);
    let huge = Change::checked([0., 0., 1e306]).unwrap();
    assert!(huge.via_uom()[2].is_infinite() && huge.via_quantity()[2].is_infinite());
    assert!(
        Projection::new(initial())
            .unwrap()
            .advance(Step {
                battery_delta_wh: huge.fields()[2],
                ..Step::default()
            })
            .is_ok()
    );
    fixture("prefix", &[valid, [1e302, 0., 0.], [-1., 0., 0.]], Some(1));
}

fn main() {
    physics::orbit();
    physics::battery();
    controls();
    let input: [Input; 257] = std::array::from_fn(|i| {
        [
            (i + 1) as f64 / 100.,
            (i + 2) as f64 / 137.,
            (i as f64 - 128.) / 97.,
        ]
    });
    let typed = input.map(|values| Change::checked(values).unwrap());
    for n in [0, 1, 256, 257] {
        let batch = &input[..n];
        fixture(&n.to_string(), batch, None);
        if n < 256 {
            continue;
        }
        measure("direct", batch, |x| x);
        measure("canonical", batch, canonical);
        measure("uom", batch, |x| Change::checked(x).unwrap().via_uom());
        measure("quantity", batch, |x| {
            Change::checked(x).unwrap().via_quantity()
        });
        let mut wire = [[0; 24]; 257];
        time("prechecked", n, || {
            pack(black_box(&typed[..n]), &mut wire[..n], Change::fields);
            black_box(&wire[..n]);
        });
        time("direct+projection", n, || {
            pack(black_box(batch), &mut wire[..n], |x| x);
            black_box(
                replay(black_box(&wire[..n]), direct, |row| {
                    black_box(row);
                })
                .unwrap(),
            );
        });
        time("canonical+projection", n, || {
            pack(black_box(batch), &mut wire[..n], canonical);
            black_box(
                replay(black_box(&wire[..n]), Change::decode, |row| {
                    black_box(row);
                })
                .unwrap(),
            );
        });
    }
}
