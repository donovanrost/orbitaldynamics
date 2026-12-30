use orbital_astro_ephemeris::*;
fn metadata() -> Metadata {
    Metadata {
        target: 10,
        observer: 301,
        axes: Axes::Icrf,
        output: Output::State,
        identity: "polynomial".into(),
        lo: -2.,
        hi: 2.,
    }
}
fn record(mid: f64) -> Record {
    Record {
        mid,
        radius: 1.,
        position: vec![[1., 0., 0.], [0., 1., 0.], [0., 0., mid]],
        velocity: Some(vec![[4., 0., 0.], [0., 1., 0.]]),
    }
}
fn piece() -> Piece {
    Piece {
        lo: -2.,
        hi: 2.,
        include_lo: true,
        include_hi: true,
        chain: vec![Grid {
            init: 0.,
            step: 2.,
            first: -1,
            records: vec![record(-1.), record(1.)],
        }],
    }
}
#[test]
fn polynomial_and_derivative() {
    let s = Source::new(metadata(), vec![piece()]).unwrap();
    for t in [-2., -1.25, -0.5, 0., 0.25, 1., 2.] {
        let mid = if t < 0. { -1. } else { 1. };
        let x = t - mid;
        assert_eq!(
            s.state(Tdb(t)),
            Ok(([2. * x * x - 1., x, mid], [4. * x, 1., 0.]))
        );
    }
    // Dividing the negative subnormal by two rounds to negative zero.
    assert_eq!(s.position(Tdb(0f64.next_down())).unwrap()[2], 1.);
    assert_eq!(s.position(Tdb(0f64.next_down() * 2.)).unwrap()[2], -1.);
    assert_eq!(s.position(Tdb(0f64.next_up())).unwrap()[2], 1.);
    assert!(s.position(Tdb(2f64.next_up())).is_err());
    assert!(s.geocentric().is_err());
}

#[test]
fn isolated_endpoint_and_bad_joins() {
    let mut a = piece();
    a.hi = 0.;
    a.include_hi = false;
    let mut point = piece();
    point.lo = 0.;
    point.hi = 0.;
    let g = &mut point.chain[0];
    g.first = 0;
    g.records = vec![record(1.)];
    g.records[0].position = vec![[9.; 3]];
    let mut b = piece();
    b.lo = 0.;
    b.include_lo = false;
    b.chain[0].first = 0;
    b.chain[0].records.remove(0);
    let s = Source::new(metadata(), vec![a.clone(), point.clone(), b.clone()]).unwrap();
    assert_eq!(s.position(Tdb(0.)), Ok([9.; 3]));
    assert!(Source::new(metadata(), vec![a.clone(), b.clone()]).is_err());
    a.include_hi = true;
    assert!(Source::new(metadata(), vec![a, point, b]).is_err());
}
#[test]
fn invalid_inputs_and_velocity_refusal() {
    for i in 0..7 {
        let mut p = piece();
        let g = &mut p.chain[0];
        match i {
            0 => g.first = 0,
            1 => g.step = 0.,
            2 => g.records[0].radius = -1.,
            3 => g.records[1].mid = f64::NAN,
            4 => g.records[0].velocity = None,
            5 => g.records[1].position.clear(),
            _ => {
                g.records.pop();
            }
        }
        assert!(Source::new(metadata(), vec![p]).is_err());
    }
    let mut p = piece();
    for r in &mut p.chain[0].records {
        r.velocity = None;
    }
    let s = Source::new(
        Metadata {
            output: Output::Position,
            ..metadata()
        },
        vec![p],
    )
    .unwrap();
    assert_eq!(s.state(Tdb(99.)), Err(Error::VelocityNotPrepared));
}
