use core::error::Error as _;
use orbital_data_storage_recorder::*;

#[test]
fn hand_derived_flows() {
    let table = include_str!("../../../packages/orbital_data_storage/test/fixtures/recorder.txt");
    for line in table.lines().filter(|l| !l.starts_with('#')) {
        let values: Vec<f64> = line
            .split_whitespace()
            .map(|v| v.parse().unwrap())
            .collect();
        let &[
            stored,
            cap,
            generated,
            write_limit,
            offer,
            tx_cap,
            read_limit,
            dt,
            ref expected @ ..,
        ] = values.as_slice()
        else {
            panic!("{line}")
        };
        let flow = Flow {
            generated,
            write_limit,
            offer,
            tx_cap,
            read_limit,
        };
        let b = balance(
            stored,
            cap,
            Interval {
                flow,
                duration_s: dt,
            },
        )
        .unwrap();
        let mut actual = vec![
            b.fill,
            b.written,
            b.delivered,
            b.overflow,
            b.write_rejected,
            b.empty,
            b.margin,
            b.drain_rate,
        ];
        let write = if write_limit <= generated {
            write_limit
        } else {
            generated
        };
        for p in pieces(stored, cap, write, b.drain_rate, dt).unwrap().iter() {
            actual.extend([p.duration_s, p.write, p.drain]);
        }
        assert!(
            actual
                .iter()
                .map(|x| x.to_bits())
                .eq(expected.iter().map(|x| x.to_bits())),
            "{line}: {actual:?}"
        );
    }
}

#[test]
fn reserved_read_port() {
    // A required playback reserves the port despite an 8 bit/s contact.
    let required = 4.0;
    let flow = Flow {
        generated: 2.,
        write_limit: 6.,
        offer: required,
        tx_cap: required,
        read_limit: 4.,
    };
    let b = balance(
        8.,
        20.,
        Interval {
            flow,
            duration_s: 4.,
        },
    )
    .unwrap();
    assert_eq!((b.fill, b.delivered), (0., 16.));
    let next = Flow {
        generated: 3.,
        offer: 8.,
        tx_cap: 3.,
        ..flow
    };
    assert_eq!(
        balance(
            b.fill,
            20.,
            Interval {
                flow: next,
                duration_s: 1.
            }
        )
        .unwrap()
        .delivered,
        3.
    );
}

#[test]
fn failures_leave_unwritten_slots_and_state_intact() {
    let flow = Flow {
        generated: 1.,
        write_limit: 2.,
        offer: 0.,
        tx_cap: 0.,
        read_limit: 0.,
    };
    let step = Interval {
        flow,
        duration_s: 1.,
    };
    let steps = [
        step,
        Interval {
            duration_s: -1.,
            ..step
        },
        step,
    ];
    let mut out = [Balance::default(); 3];
    assert_eq!(
        intervals(0., 2., &steps, &mut out[..2]),
        Err(StepError {
            index: 0,
            error: Error::OutputTooShort
        })
    );
    assert_eq!(out, [Balance::default(); 3]);
    let failure = intervals(0., 2., &steps, &mut out).unwrap_err();
    assert_eq!(failure.error, Error::Negative);
    assert_eq!(failure.to_string(), "recorder step 1 failed");
    assert_eq!(
        failure.source().unwrap().downcast_ref::<Error>(),
        Some(&Error::Negative)
    );
    assert_eq!(failure.index, 1);
    assert_eq!(
        failure.index,
        out.iter().take_while(|b| **b != Balance::default()).count()
    );
    assert_eq!(out[0].fill, 1.);
    assert_eq!(out[1..], [Balance::default(); 2]);
    assert_eq!(instant(3., 2., 0., 0.), Err(Error::AboveCapacity));
    assert_eq!(
        instant(f64::MAX, f64::MAX, f64::MAX, 0.),
        Err(Error::NonFinite)
    );
    let mut recorder = RecorderMb::new(1., 5.).unwrap();
    let mut change = Change {
        produced_bit: bits(1.),
        offered_bit: f64::NAN,
    };
    assert_eq!(recorder.advance(change), Err(Error::NonFinite));
    change.offered_bit = bits(0.5);
    assert_eq!(recorder.advance(change).unwrap().fill, 1.5);
    assert_eq!(
        instant_mb(8., 10., 5., 1.).unwrap(),
        OutcomeMb {
            fill: 10.,
            delivered: 1.,
            overflow: 2.,
            empty: 0.
        }
    );
    assert_eq!(bits(1.), 8_000_000.);
    assert_eq!(megabytes(4_000_000.), 0.5);
}

#[test]
fn saturated_fill_survives_decimal_round_trip() {
    let mut seed = 0x7b73_291a_02ec_a409_u64;
    for i in 0..1_000_000 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        // Include subnormals and stay below overflow when scaling by 8e6.
        let capacity = match i % 4 {
            0 => (seed >> 12) as f64,
            1 => (seed >> 12) as f64 / 1000.,
            _ => f64::from_bits(seed % (2023_u64 << 52)),
        };
        let mut recorder = RecorderMb::new(0., capacity).unwrap();
        let mut change = Change {
            produced_bit: bits(capacity),
            offered_bit: 0.,
        };
        recorder.advance(change).unwrap();
        change.produced_bit = 0.;
        recorder
            .advance(change)
            .unwrap_or_else(|e| panic!("{capacity:e} MB: {e:?}"));
    }
}
