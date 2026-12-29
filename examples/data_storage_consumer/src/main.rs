use orbital_data_storage_recorder::*;

fn main() {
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
