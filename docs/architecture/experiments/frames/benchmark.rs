//! Link one downstream caller and key representation per executable.
#[allow(dead_code)]
mod fixtures;
use fixtures::*;
use frame_study::*;
use std::{hint::black_box, time::Instant};

fn time(mut call: impl FnMut()) {
    const N: usize = 8192;
    for _ in 0..32 {
        call();
    }
    let mut times = [0.; 9];
    for t in &mut times {
        let start = Instant::now();
        for _ in 0..N {
            call();
        }
        *t = start.elapsed().as_secs_f64() * 1e9 / (N * 256) as f64;
    }
    times.sort_by(f64::total_cmp);
    println!("ns/item {:.2} [{:.2}, {:.2}]", times[4], times[0], times[8]);
}

#[cfg(not(feature = "raw"))]
fn consume<S: Key, M: Key, D: Key>((a, b, c): (S, M, D), (first, last): (Motion, Motion)) {
    let prepared = edge(a, b, first).then(edge(b, c, last)).unwrap();
    let batch = std::array::from_fn::<_, 256, _>(|i| {
        let v = V([0.001 * i as f64, 0.02, 1.]);
        #[cfg(feature = "station")]
        let value = State(PointKm(v), VelocityKmPerS(V([0.01, 0.1, -0.04])));
        #[cfg(feature = "sensor")]
        let value = FreeVector(v);
        At {
            frame: a,
            stamp: DATE,
            value,
        }
    });
    print!(
        "transform={} input={} ",
        size_of_val(&prepared),
        size_of_val(&batch[0])
    );
    time(|| {
        let transform = black_box(&prepared);
        for &x in black_box(&batch) {
            #[cfg(feature = "station")]
            let y = transform.state(x);
            #[cfg(feature = "sensor")]
            let y = transform.vector(x);
            black_box(y.unwrap());
        }
    });
}

// Plain prepared arrays for context. Excludes epoch, validity and frame checks.
#[cfg(feature = "raw")]
fn raw((first, last): (Motion, Motion)) {
    let rotation = baseline(last).compose(baseline(first));
    #[cfg(feature = "station")]
    {
        let (p, u) =
            baseline(last).apply(first.origin.position_km().0, first.origin.velocity_km_s().0);
        let origin = (
            V(p) + last.origin.position_km(),
            V(u) + last.origin.velocity_km_s(),
        );
        let batch = std::array::from_fn::<_, 256, _>(|i| {
            ([0.001 * i as f64, 0.02, 1.], [0.01, 0.1, -0.04])
        });
        print!(
            "transform={} input={} ",
            size_of_val(&rotation) + size_of_val(&origin),
            size_of_val(&batch[0])
        );
        time(|| {
            let k = black_box(&rotation);
            let (p, u) = black_box(origin);
            for &(r, v) in black_box(&batch) {
                let (x, y) = k.apply(r, v);
                black_box((V(x) + p, V(y) + u));
            }
        });
    }
    #[cfg(feature = "sensor")]
    {
        let batch = std::array::from_fn::<_, 256, _>(|i| [0.001 * i as f64, 0.02, 1.]);
        print!(
            "transform={} input={} ",
            size_of_val(&rotation.matrix),
            size_of_val(&batch[0])
        );
        time(|| {
            let matrix = black_box(&rotation.matrix);
            for &r in black_box(&batch) {
                black_box(orbital_orientation::rotate(*matrix, r));
            }
        });
    }
}

fn main() {
    #[cfg(all(feature = "station", feature = "raw"))]
    raw(orbit());
    #[cfg(all(feature = "sensor", feature = "raw"))]
    raw(attitude());
    #[cfg(all(feature = "station", feature = "static-keys"))]
    consume(
        (
            Frame(ThisStation, Itrf),
            Frame(Earth, Itrf),
            Frame(Earth, Gcrf),
        ),
        orbit(),
    );
    #[cfg(all(feature = "station", feature = "mixed-keys"))]
    consume(
        (
            Frame(Station(7), Itrf),
            Frame(Earth, Itrf),
            Frame(Earth, Gcrf),
        ),
        orbit(),
    );
    #[cfg(all(feature = "station", feature = "dynamic-keys"))]
    consume(
        (
            Frame(Origin(2), Axes(1)),
            Frame(Origin(1), Axes(1)),
            Frame(Origin(1), Axes(2)),
        ),
        orbit(),
    );
    #[cfg(all(feature = "sensor", feature = "static-keys"))]
    consume(
        (
            Frame(ThisSensor, Payload),
            Frame(ThisVehicle, Body),
            Frame(Earth, Gcrf),
        ),
        attitude(),
    );
    #[cfg(all(feature = "sensor", feature = "mixed-keys"))]
    consume(
        (
            Frame(Sensor(11), Payload),
            Frame(Vehicle(9), Body),
            Frame(Earth, Gcrf),
        ),
        attitude(),
    );
    #[cfg(all(feature = "sensor", feature = "dynamic-keys"))]
    consume(
        (
            Frame(Origin(3), Axes(3)),
            Frame(Origin(4), Axes(4)),
            Frame(Origin(1), Axes(2)),
        ),
        attitude(),
    );
}
