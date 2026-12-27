//! Independent checks of wavelength, point-ahead angle and turbulence height.
use crate::Case;

impl Case {
    /// Replace the equivalent layers with integrated vertical Hufnagel-Valley
    /// 5/7 slabs. Use their strength-weighted heights, retaining the slant factor.
    pub fn hv57(&mut self, elevation: f64) {
        let sine = elevation.to_radians().sin();
        let edges = [
            0, 50, 100, 200, 400, 800, 1600, 3000, 5000, 7000, 9000, 11000, 13000, 16000, 20000,
        ];
        self.layers = edges
            .windows(2)
            .map(|bin| {
                let (mut j, mut moment) = (0., 0.);
                for i in bin[0]..bin[1] {
                    let h = i as f64 + 0.5;
                    let c = 8.148e-56 * 21_f64.powi(2) * h.powi(10) * (-h / 1000.).exp()
                        + 2.7e-16 * (-h / 1500.).exp()
                        + 1.7e-14 * (-h / 100.).exp();
                    j += c;
                    moment += h * c;
                }
                (moment / (j * sine), j / sine)
            })
            .collect();
    }
}
