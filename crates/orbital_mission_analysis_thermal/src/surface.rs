//! Environmental heating of prescribed surfaces. Effective inputs include
//! area and optical factors. Fold emission into the node once per segment.
use crate::{diffuse_flux, earth_view_factor};
type V = [f64; 3];
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[derive(Debug, Clone, Copy)]
pub struct Surface {
    pub node: usize,
    pub normal: V,
    pub direct_w: f64,
    pub albedo_w: f64,
    pub infrared_w: f64,
    pub emission_w_k4: f64,
    pub space_w: f64,
}

/// Shared by all surfaces at one midpoint. Supply a body-to-inertial
/// rotation for body normals, or no rotation for inertial normals.
pub struct Illumination {
    nadir: V,
    ray: V,
    visible: f64,
    zenith: f64,
    radius_ratio: f64,
    rotation: Option<[V; 3]>,
}
impl Illumination {
    #[inline]
    pub fn new(
        position_km: V,
        ray: V,
        visible: f64,
        radius_km: f64,
        rotation: Option<[V; 3]>,
    ) -> Self {
        let d = dot(position_km, position_km).sqrt();
        let nadir = position_km.map(|x| x * (-1. / d));
        let zenith = (-dot(nadir, ray)).max(0.);
        Self {
            nadir,
            ray,
            visible,
            zenith,
            radius_ratio: radius_km / d,
            rotation,
        }
    }
    #[inline]
    pub fn absorbed_w(&self, s: &Surface) -> f64 {
        let normal = self
            .rotation
            .map_or(s.normal, |rows| rows.map(|row| dot(row, s.normal)));
        let view = earth_view_factor(self.radius_ratio, dot(self.nadir, normal));
        diffuse_flux(
            s.direct_w * dot(normal, self.ray).max(0.),
            self.visible,
            view,
            self.zenith,
            s.albedo_w,
            s.infrared_w,
            s.space_w,
        )
    }
}

#[test]
fn sunlit_and_nadir_faces() {
    let light = Illumination::new([2., 0., 0.], [1., 0., 0.], 0.5, 1., None);
    let face = Surface {
        node: 0,
        normal: [1., 0., 0.],
        direct_w: 10.,
        albedo_w: 0.,
        infrared_w: 0.,
        space_w: 0.,
        emission_w_k4: 0.,
    };
    assert_eq!(light.absorbed_w(&face), 5.);
    let down = Surface {
        normal: [-1., 0., 0.],
        ..face
    };
    assert_eq!(
        light.absorbed_w(&Surface {
            albedo_w: 8.,
            ..down
        }),
        2.
    );
    assert_eq!(
        light.absorbed_w(&Surface {
            infrared_w: 12.,
            ..down
        }),
        3.
    );
    assert_eq!(
        light.absorbed_w(&Surface {
            space_w: 4.,
            ..down
        }),
        3.
    );
    assert_eq!(earth_view_factor(0.5, 1.), 0.25);
    assert_eq!(earth_view_factor(0.5, -1.), 0.);
}
