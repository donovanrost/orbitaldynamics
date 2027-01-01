use orbital_data_storage_recorder::*;

fn main() {
    fifo();
    let interval = |generated, offer, duration_s| Interval {
        duration_s,
        flow: Flow {
            generated,
            write_limit: 4.,
            offer,
            tx_cap: 6.,
            read_limit: 5.,
        },
    };
    let steps = [
        interval(4., 0., 2.),
        interval(5., 2., 3.),
        interval(1., 5., 3.),
    ];
    assert_eq!(BITS_PER_DECIMAL_MEGABYTE, 8e6);
    // Preserve the failing interval and its typed cause across an application boundary.
    let rejected = || -> Result<(), Box<dyn core::error::Error>> {
        intervals(0., 10., &steps, &mut [])?;
        Ok(())
    };
    let error = rejected().unwrap_err();
    assert_eq!(error.to_string(), "recorder step 0 failed");
    assert_eq!(
        error.source().unwrap().downcast_ref::<Error>(),
        Some(&Error::OutputTooShort)
    );

    let mut out = [Balance::default(); 3];
    assert_eq!(intervals(0., 10., &steps, &mut out), Ok(0.));
    // 8 generated, then 15 more with 3 rejected and 4 lost. Last
    // interval serves the remaining 10 plus 3 incoming bits of 15 requested.
    assert_eq!(out.map(|b| b.fill), [8., 10., 0.]);
    assert_eq!(
        (out[1].write_rejected, out[1].overflow, out[1].delivered),
        (3., 4., 6.)
    );
    assert_eq!((out[2].delivered, out[2].empty), (13., 2.));
    let split = pieces(8., 10., 4., 2., 3.).unwrap();
    assert!(
        split
            .iter()
            .map(|p| (p.duration_s, p.write, p.drain))
            .eq([(1., 4., 2.), (2., 2., 2.)])
    );
    assert_eq!(instant(0., 10., 5., 2.).unwrap().fill, 3.);

    // Same end-ordered activity effects as the ground trace, including
    // the ignored third activity and a request larger than inventory.
    let mut recorder = RecorderMb::new(2., 10.).unwrap();
    for (produced, offered, fill, overflow, empty) in [
        (9., 1., 10., 0., 0.),
        (3., 1., 10., 2., 0.),
        (0., 0., 10., 0., 0.),
        (1., 13., 0., 0., 2.),
        (-0., 0., 0., 0., 0.),
    ] {
        let b = recorder
            .advance(Change {
                produced_bit: bits(produced),
                offered_bit: bits(offered),
            })
            .unwrap();
        assert_eq!((b.fill, b.overflow, b.empty), (fill, overflow, empty));
    }
}

fn fifo() {
    use orbital_data_storage_ledger::{
        Activity::*,
        Asset, Kind,
        Number::{Float as F, Integer as I},
        Row, replay,
    };
    let product = |source| Generate {
        source,
        kind: Kind::Product,
    };
    let asset = Asset {
        start: I(0),
        stop: I(100),
        capacity: I(6),
        max_write: None,
        max_read: None,
        initial: vec![(I(2), None), (I(2), Some(I(-1)))],
        contacts: 1,
        order: None,
        rows: vec![
            Row {
                start: I(1),
                end: I(1),
                amount: I(2),
                activity: product(0),
            },
            Row {
                start: I(1),
                end: I(1),
                amount: I(2),
                activity: product(1),
            },
            Row {
                start: I(2),
                end: I(5),
                amount: I(2),
                activity: Offer {
                    contact: 0,
                    playback_cap: I(2),
                },
            },
            Row {
                start: F(3.5),
                end: F(3.5),
                amount: I(0),
                activity: product(0),
            },
        ],
    };
    let r = replay(&asset).unwrap();
    // Only one bit fits from each product. The two unknown bits leave first.
    assert_eq!(r.censored, I(2));
    assert_eq!(r.censored_age_bit_s, I(5));
    assert_eq!(r.totals.delivered, I(6));
    assert_eq!(r.totals.overflow, I(2));
    assert_eq!(r.totals.backlog, I(0));
    for s in r.sources.values() {
        assert_eq!(
            (s.delivered, s.overflow, s.last_delivery),
            (I(1), I(1), Some(I(5)))
        );
    }
    let l = r.latency.unwrap();
    assert_eq!((l.min_s, l.mean_s, l.max_s), (I(3), I(4), I(5)));
    assert_eq!((l.p50_s, l.p90_s, l.p99_s), (I(4), F(4.8), F(4.98)));
}
