use orbital_resources_energy::{Outcome, trace};

fn main() {
    let mut rows = [Outcome::default(); 4];
    let remaining = trace(3., 5., &[-4., 6., 0., -2.5], &mut rows).unwrap();
    assert_eq!(rows[0].depletion_wh, 1.);
    assert_eq!(rows[1].overflow_wh, 1.);
    assert_eq!(rows[2].remaining_wh, 5.);
    assert_eq!(rows[3].charge_fraction, 0.5);
    assert_eq!(remaining, 2.5);
}
