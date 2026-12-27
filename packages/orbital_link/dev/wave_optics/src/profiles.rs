//! Independent checks of wavelength, point-ahead angle and turbulence height.
use crate::Case;

impl Case {
    /// Replace the equivalent layers with integrated vertical Hufnagel-Valley
    /// 5/7 slabs. Use their strength-weighted heights, retaining the slant factor.
    pub fn hv57(&mut self, elevation: f64) {
        self.site(elevation, 0.);
    }
    /// Height above sea level in metres, with the surface term relative to the site.
    pub fn site(&mut self, elevation: f64, altitude: f64) {
        self.slabs(elevation, altitude, false)
    }
    /// Optionally bisect each vertical interval before integrating it.
    pub fn slabs(&mut self, elevation: f64, altitude: f64, bisect: bool) {
        let sine = elevation.to_radians().sin();
        let edges = [
            0, 50, 100, 200, 400, 800, 1600, 3000, 5000, 7000, 9000, 11000, 13000, 16000, 20000,
        ];
        let mut bins = vec![0];
        for pair in edges.windows(2) {
            if bisect {
                bins.push((pair[0] + pair[1]) / 2);
            }
            bins.push(pair[1]);
        }
        self.layers = bins
            .windows(2)
            .map(|bin| {
                let (mut j, mut moment) = (0., 0.);
                for i in bin[0]..bin[1] {
                    let h = i as f64 + 0.5;
                    let z = h + altitude;
                    let c = 8.148e-56 * 21_f64.powi(2) * z.powi(10) * (-z / 1000.).exp()
                        + 2.7e-16 * (-z / 1500.).exp()
                        + 1.7e-14 * (-h / 100.).exp();
                    j += c;
                    moment += h * c;
                }
                (moment / (j * sine), j / sine)
            })
            .collect();
    }
}
