//! A disconnected spacecraft with a canted chemical cluster and an electric unit.
use orbital_propulsion_system::{PointError, Reserve, Tank, Unit, Vector3, Volume, combine};

fn main() {
    let x = 0.984807753012208;
    let y = 0.17364817766693033;
    let axes = [[x, y, 0.], [x, -y, 0.], [x, 0., y], [x, 0., -y]];
    let units = axes.map(|v| Unit::checked(1., 220., Vector3(v), f64::sqrt).unwrap());
    let bol = combine(&units, 1., f64::sqrt).unwrap();
    // Independent closed forms for four equal jets canted by ten degrees.
    let cosine = 10_f64.to_radians().cos();
    assert!((bol.thrust_n() - 4. * cosine).abs() < 1e-14);
    assert!((bol.isp_s() - 220. * cosine).abs() < 1e-12);
    assert_eq!(bol.mass_flow_kg_s(), 4. / (220. * 9.80665));
    assert_eq!(bol.axis_body(), Vector3([1., 0., 0.]));
    let subset = combine(&[units[0], units[2]], 0.5, f64::sqrt).unwrap();
    assert!((subset.thrust_n() - 0.5 * (2. + 2. * cosine * cosine).sqrt()).abs() < 1e-14);
    assert_eq!(subset.mass_flow_kg_s(), bol.mass_flow_kg_s() / 2.);
    let electric = Unit::checked(0.02, 1200., Vector3([1., 0., 0.]), f64::sqrt).unwrap();
    assert_eq!(combine(&[electric], 1., f64::sqrt).unwrap().isp_s(), 1200.);
    let opposite = Unit::checked(0.02, 1200., Vector3([-1., 0., 0.]), f64::sqrt).unwrap();
    assert_eq!(
        combine(&[electric, opposite], 1., f64::sqrt),
        Err(PointError::Cancelled)
    );
    let tank = Tank {
        max_load_kg: 200.,
        volume: Some(Volume {
            volume_m3: 0.25,
            density_kg_m3: 1000.,
        }),
    };
    let mut masses = [0.; 1];
    let pool = tank
        .load(45., 5., &[Reserve::FractionOfMaxLoad(0.001)], &mut masses)
        .unwrap();
    assert_eq!(masses, [0.2]);
    assert_eq!(pool.ullage_m3(), Some(0.245));
    let mut balance = pool.balance();
    assert_eq!((balance.floor_kg(), balance.usable_kg()), (45.2, 4.8));
    let mut refused = None;
    for (i, required) in [1., 2., 3., 0.1].into_iter().enumerate() {
        let charge = balance.charge(required).unwrap();
        if charge.exhausted {
            assert_eq!(charge.charged_kg, 0.);
            refused = Some(i);
            break;
        }
    }
    assert_eq!(refused, Some(2));
    assert_eq!(balance.consumed_kg(), 3.);
    assert_eq!(balance.mass_kg(), 47.);
    println!("{bol:?} {pool:?} refused {refused:?} {balance:?}");
}
