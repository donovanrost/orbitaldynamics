use core::error::Error as _;
use orbital_resources_energy::*;
#[test]
fn exact_rows() {
    for line in include_str!("../../../packages/orbital_resources/test/fixtures/energy.txt")
        .lines()
        .filter(|s| !s.starts_with('#'))
    {
        let v: Vec<f64> = line
            .split_whitespace()
            .map(|s| s.parse().unwrap())
            .collect();
        let row = Battery::new(v[0], v[1]).unwrap().advance(v[2]).unwrap();
        let actual = [
            row.unconstrained_wh,
            row.depletion_wh,
            row.overflow_wh,
            row.remaining_wh,
            row.charge_fraction,
        ];
        assert!(
            actual
                .iter()
                .map(|x| x.to_bits())
                .eq(v[3..].iter().map(|x| x.to_bits()))
        );
    }
}
#[test]
fn failures_preserve_suffix_and_last_state() {
    let mut out = [Outcome::default(); 2];
    for (initial, cap, error) in [
        (0., 0., Error::InvalidCapacity),
        (2., 1., Error::OutsideCapacity),
        (0., f64::NAN, Error::NonFinite),
        (0., 1., Error::OutputTooShort),
    ] {
        assert_eq!(
            trace(initial, cap, &[1.; 3], &mut out),
            Err(StepError { index: 0, error })
        );
    }
    let failure = trace(0., 1., &[1., f64::NAN], &mut out).unwrap_err();
    assert_eq!(
        failure,
        StepError {
            index: 1,
            error: Error::NonFinite
        }
    );
    assert_eq!(out[0].remaining_wh, 1.);
    assert_eq!(failure.to_string(), "energy step 1 failed");
    assert_eq!(
        failure.source().unwrap().downcast_ref::<Error>(),
        Some(&Error::NonFinite)
    );
    assert_eq!(out[1], Outcome::default());
    let mut b = Battery::new(f64::MAX, f64::MAX).unwrap();
    assert_eq!(b.advance(f64::MAX), Err(Error::NonFinite));
    assert_eq!(b.advance(0.).unwrap().charge_fraction, 1.);
}
