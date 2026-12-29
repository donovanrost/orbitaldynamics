use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};

#[test]
fn admission_preserves_signs_and_rejects_exceptional_norms() {
    for component in [
        0.,
        f64::from_bits(1),
        1e-200,
        2.,
        f64::MAX,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::NAN,
    ] {
        for i in 0..4 {
            let mut q = Quaternion([0.; 4]);
            q.0[i] = component;
            assert!(UnitQuaternion::checked(q).is_none());
        }
    }
    let raw = Quaternion([-0., 0., -1., -0.]);
    let unit = UnitQuaternion::checked(raw).unwrap();
    assert_eq!(
        unit.quaternion().0.map(f64::to_bits),
        raw.0.map(f64::to_bits)
    );
    assert!(raw.leading_negative());
    assert!(!Quaternion([-0.; 4]).leading_negative());
    let near = Quaternion([1. + 9e-13, 0., 0., 0.]);
    assert!(UnitQuaternion::checked(near).is_some());
    assert!(UnitQuaternion::checked(near.product(near)).is_none());
}

#[test]
fn right_factor_acts_first_and_both_covers_agree() {
    let x = Vector3([1., 0., 0.]);
    let y = Vector3([0., 1., 0.]);
    let z = Vector3([0., 0., 1.]);
    let a = Quaternion([0.5, 0.5, 0.5, 0.5]);
    let b = Quaternion([0., 1., 0., 0.]);
    for sign in [-1., 1.] {
        let q = Quaternion(a.0.map(|v| v * sign));
        let r = UnitQuaternion::checked(q).unwrap();
        assert_eq!(r.rotate(x), y);
        assert_eq!(r.rotate(y), z);
        assert_eq!(r.conjugate().rotate(z), y);
        let combined = UnitQuaternion::checked(q.product(b)).unwrap();
        assert_eq!(combined.rotate(y), Vector3([0., 0., -1.]));
        assert_eq!(
            combined.rotate(y),
            r.rotate(UnitQuaternion::checked(b).unwrap().rotate(y))
        );
    }
}
