use orbital_estimation_navigation::*;
#[derive(Clone, Copy)]
pub struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
pub type Nav = Navigator<Host>;

pub fn prior() -> Prior {
    let mut factor = [0.; 21];
    for i in [0, 2, 5, 9, 14, 20] {
        factor[i] = if i < 6 { 0.005 } else { 0.00005 };
    }
    Prior {
        tag: 0,
        last_accepted: 0,
        state: [6778.1363, 0., 0., 0., 4.601135142831248, 6.134846857108332],
        factor,
    }
}
pub fn fix(value: State) -> Fix {
    let mut covariance = [[0.; 6]; 6];
    for (i, row) in covariance.iter_mut().enumerate() {
        row[i] = if i < 3 {
            0.005_f64.powi(2)
        } else {
            0.00005_f64.powi(2)
        };
    }
    Fix {
        tag: MINUTE,
        value,
        covariance,
    }
}
pub fn ready() -> Nav {
    let mut n = Nav::gnss_minute();
    n.initialize(&prior()).unwrap();
    n
}
pub fn coast() -> Prior {
    let mut n = ready();
    assert_eq!(
        n.step(MINUTE, None, &mut Scratch::default()).status,
        Status::Missing
    );
    n.estimate().unwrap().orbit
}
