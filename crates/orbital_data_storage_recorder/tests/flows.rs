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
        for p in pieces(stored, cap, write_limit.min(generated), b.drain_rate, dt)
            .unwrap()
            .iter()
        {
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
        Err(Error::OutputTooShort)
    );
    assert_eq!(out, [Balance::default(); 3]);
    assert_eq!(intervals(0., 2., &steps, &mut out), Err(Error::Negative));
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
