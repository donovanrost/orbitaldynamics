use orbital_attitude_agility::envelope::*;

#[test]
fn signed_room_strict_ties_and_rounding() {
    let unit = Interval {
        low: -0.25,
        high: 0.5,
        inertia: 1.,
        capacity: 1.,
    };
    let reverse = Interval {
        inertia: -1.,
        ..unit
    };
    assert_eq!(speed(&[unit, unit], 0.75), Ok((0.75, None)));
    assert_eq!(speed(&[unit, reverse, reverse], 1.), Ok((0.5, Some(1))));
    assert_eq!(unit.margin(0.75), Ok(0.));
    assert_eq!(reverse.margin(0.75), Ok(-0.25));
    assert_eq!(
        scaled_margin(facet_margin(&[unit, reverse], 0.75).unwrap(), 4.),
        Ok(-1.)
    );
    let row = Interval {
        low: 0.,
        high: 0.,
        inertia: 25.,
        capacity: 7.,
    };
    assert_eq!(speed(&[row, row], 1.), Ok((0.28, Some(1))));
    assert_eq!(speed(&[row], f64::MAX), Err(Failure::Arithmetic));
}

#[test]
fn gyro_tolerance_and_shared_motor_loads() {
    let line = Line {
        inertia: 0.,
        gyro: 1.,
        available: 0.,
    };
    assert_eq!(acceleration(&[line], 1e-14, 2.), Ok((2., None)));
    assert_eq!(
        acceleration(&[line], 1e-14f64.next_up(), 2.),
        Ok((-1., Some(0)))
    );
    let mixed = Line {
        inertia: 2.,
        gyro: 1.,
        available: 1.,
    };
    assert_eq!(acceleration(&[mixed, mixed], 0.5, 1.), Ok((0.25, Some(0))));
    let loads = [
        mixed.load(0.5, 0.25).unwrap(),
        line.load(0.5, 0.25).unwrap(),
    ];
    assert_eq!(torque_margin(&loads, &[(0, 1.), (1, 2.)]), Ok(0.));
    assert_eq!(torque_margin(&loads, &[(0, 2.), (1, 1.)]), Ok(0.5));
    assert_eq!(
        torque_margin(&loads, &[(2, 1.)]),
        Err(Failure::InvalidModel)
    );
}

#[test]
fn signed_zero_keeps_the_first_operand() {
    // A synthetic zero-capacity row isolates the sign of room and load.
    let row = Interval {
        low: -0.,
        high: -0.,
        inertia: 1.,
        capacity: -0.,
    };
    let (v, binding) = speed(&[row], 1.).unwrap();
    assert_eq!(binding, Some(0));
    assert_eq!(v.to_bits(), (-0f64).to_bits());
    let other = Interval { high: 0., ..row };
    assert_eq!(row.margin(0.).unwrap().to_bits(), 0f64.to_bits());
    assert_eq!(other.margin(0.).unwrap().to_bits(), (-0f64).to_bits());
    for rows in [[row, other], [other, row]] {
        assert_eq!(
            facet_margin(&rows, 0.).unwrap().to_bits(),
            rows[0].margin(0.).unwrap().to_bits()
        );
    }
}
