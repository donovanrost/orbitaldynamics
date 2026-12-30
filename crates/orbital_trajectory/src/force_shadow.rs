//! Uniform apparent disks for force stages. The observer and geometric source
//! positions are simultaneous, in km relative to the spherical occulter.
//! Unlike event search, force switching uses sine differences for nesting.
use super::{dot, lens, norm, scale, sub, Depth, DiskRadii, V};

fn cross([x, y, z]: V, [u, v, w]: V) -> V {
    [y * w - z * v, z * u - x * w, x * v - y * u]
}
fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}

/// Resolved depth for one stage. A body behind the source is unobscured.
pub struct Disks(Option<Foreground>);

struct Foreground {
    source: V,
    body: V,
    ds: f64,
    db: f64,
    sa: f64,
    sb: f64,
}

impl Disks {
    /// Radii are (source, occulter) in km. Inside includes either surface.
    pub fn new(r: V, sun: V, radii: DiskRadii) -> Result<Self, Depth> {
        let (rs, rb) = (radii.source_km, radii.occulter_km);
        if !(rs.is_finite() && rb.is_finite() && rs > 0. && rb > 0.) {
            return Err(Depth::Invalid);
        }
        let source = sub(sun, r);
        let body = sub([0.; 3], r);
        let ds = norm(source);
        let db = norm(body);
        if !ds.is_finite() || !db.is_finite() {
            return Err(Depth::Invalid);
        }
        if ds <= rs || db <= rb {
            return Err(Depth::Inside);
        }
        if db - rb > ds + rs {
            return Ok(Self(None));
        }
        if db + rb >= ds - rs {
            return Err(Depth::Unresolved);
        }
        let (sa, sb) = (rs / ds, rb / db);
        Ok(Self(Some(Foreground {
            source,
            body,
            ds,
            db,
            sa,
            sb,
        })))
    }

    /// Signed outer, umbra and antumbra margins. Negative means inside.
    /// This evaluates the surfaces only. The integrator owns root location.
    pub fn switching_margins(&self) -> Result<V, Depth> {
        let Some(f) = &self.0 else { return Ok([1.; 3]) };
        // Contact evaluation divides once, after the dot. Normalizing each
        // vector first can reverse a sign at a bracket endpoint.
        let denominator = f.ds * f.db;
        let cosine = dot(f.source, f.body) / denominator;
        if !denominator.is_finite() || !cosine.is_finite() {
            return Err(Depth::Invalid);
        }
        let (outer, inner) = f.margins(cosine);
        Ok([outer, (f.sa - f.sb).max(inner), (f.sb - f.sa).max(inner)])
    }

    /// Visible fraction, without evaluating derivatives.
    pub fn visible(&self) -> Result<f64, Depth> {
        self.evaluate(false).map(|x| x.0)
    }

    /// Fraction and position gradient per km at fixed source position.
    /// Concentric equal disks have the zero subgradient.
    pub fn lighting_gradient(&self) -> Result<(f64, V), Depth> {
        self.evaluate(true)
    }

    fn evaluate(&self, gradient: bool) -> Result<(f64, V), Depth> {
        let Some(f) = &self.0 else {
            return Ok((1., [0.; 3]));
        };
        let (nu, g) = f.evaluate(gradient);
        if nu.is_finite() && g.iter().all(|x| x.is_finite()) {
            Ok((nu, g))
        } else {
            Err(Depth::Invalid)
        }
    }
}

impl Foreground {
    fn margins(&self, cosine: f64) -> (f64, f64) {
        let (a, b) = (self.sa, self.sb);
        let product = ((1. - a * a) * (1. - b * b)).sqrt();
        (product - a * b - cosine, product + a * b - cosine)
    }

    fn evaluate(&self, gradient: bool) -> (f64, V) {
        let (ds, db) = (self.ds, self.db);
        let (u, v) = (scale(self.source, 1. / ds), scale(self.body, 1. / db));
        let cosine = dot(u, v);
        if self.margins(cosine).0 > 0. {
            return (1., [0.; 3]);
        }
        let (a, b) = (self.sa.asin(), self.sb.asin());
        let normal = cross(u, v);
        let length = norm(normal);
        let d = length.atan2(cosine);
        if d <= b - a {
            return (0., [0.; 3]);
        }
        if d >= a + b {
            return (1., [0.; 3]);
        }
        let radii = || (scale(u, a.tan() / ds), scale(v, b.tan() / db));
        if d <= a - b {
            let nu = 1. - b * b / (a * a);
            if !gradient {
                return (nu, [0.; 3]);
            }
            let (ga, gb) = radii();
            return (
                nu,
                add(
                    scale(ga, 2. * b * b / (a * a * a)),
                    scale(gb, -2. * b / (a * a)),
                ),
            );
        }
        let (nu, [alpha, beta], h) = lens(a, b, d);
        if !gradient {
            return (nu, [0.; 3]);
        }
        let (ga, gb) = radii();
        let n = scale(normal, 1. / length);
        let gd = add(scale(cross(n, u), 1. / ds), scale(cross(v, n), 1. / db));
        let area = std::f64::consts::PI * a * a;
        let g = add(
            scale(ga, 2. * (1. - nu) / a - 2. * a * alpha / area),
            scale(gb, -2. * b * beta / area),
        );
        (nu, add(g, scale(gd, 2. * h / area)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn underflowed_angular_radius_keeps_the_scalar_gate() {
        let tiny = f64::from_bits(1);
        for radii in [
            DiskRadii {
                source_km: tiny,
                occulter_km: 1.,
            },
            DiskRadii {
                source_km: 1.,
                occulter_km: tiny,
            },
        ] {
            let disks = Disks::new([10., 0., 0.], [100., 0., 0.], radii).unwrap();
            assert_eq!(disks.lighting_gradient(), Ok((1., [0.; 3])));
            assert!(disks.switching_margins().unwrap()[0] > 0.);
        }
    }

    // Adjacent x coordinates bracketing each switch in the scalar reference.
    // The rounded visible area alone cannot identify either crossing.
    #[test]
    fn adjacent_contact_signs() {
        let sun = [26507192.25823823, -132753652.18549876, -57555720.08034359];
        for (branch, x, y) in [
            (1, 4961.195353857961_f64, 7559.718238383017),
            (0, 5026.128422102245, 7572.683556440433),
        ] {
            let margin = |x| {
                Disks::new(
                    [x, y, 2738.859166729143],
                    sun,
                    DiskRadii {
                        source_km: 695700.,
                        occulter_km: 6378.1363,
                    },
                )
                .unwrap()
                .switching_margins()
                .unwrap()[branch]
            };
            assert!(margin(x) < 0.);
            assert!(margin(x.next_up()) > 0.);
        }
    }

    #[test]
    fn depth_order_and_equal_disks() {
        let at = |x| {
            Disks::new(
                [x, 0., 0.],
                [100., 0., 0.],
                DiskRadii {
                    source_km: 8.,
                    occulter_km: 2.,
                },
            )
        };
        for x in [2., 92.] {
            assert!(matches!(at(x), Err(Depth::Inside)))
        }
        for x in [45., 55.] {
            assert!(matches!(at(x), Err(Depth::Unresolved)))
        }
        let behind = at(56.).unwrap();
        assert_eq!(behind.visible(), Ok(1.));
        assert_eq!(behind.switching_margins(), Ok([1.; 3]));
        let equal = Disks::new(
            [-10., 0., 0.],
            [90., 0., 0.],
            DiskRadii {
                source_km: 10.,
                occulter_km: 1.,
            },
        )
        .unwrap();
        assert_eq!(equal.lighting_gradient(), Ok((0., [0.; 3])));
        let annular = at(-50.).unwrap();
        let (nu, g) = annular.lighting_gradient().unwrap();
        assert!(nu > 0. && nu < 1.);
        assert!(annular.switching_margins().unwrap()[2] < 0.);
        let h = 1e-4;
        let slope = (at(-50. + h).unwrap().visible().unwrap()
            - at(-50. - h).unwrap().visible().unwrap())
            / (2. * h);
        assert!((g[0] - slope).abs() < 1e-10);
    }
}
