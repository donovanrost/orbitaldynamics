/// Physical spherical radii in km, independent of observer position.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DiskRadii {
    pub source_km: f64,
    pub occulter_km: f64,
}
