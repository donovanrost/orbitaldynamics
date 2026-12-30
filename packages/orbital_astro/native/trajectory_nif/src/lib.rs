//! The borrowed trajectory is valid only for the calling NIF's environment.
use orbital_trajectory::{Reconstruction, Source};

pub fn reconstruction(spec: (u8, f64, f64)) -> Option<Reconstruction> {
    Reconstruction::new(spec)
}
use rustler::{Binary, Error, NifResult};
pub type Handle<'a> = (
    (u32, Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>),
    Binary<'a>,
    f64,
    (u8, f64, f64),
);
pub fn decode(((version, h, c, s, d), anchors, step, model): Handle<'_>) -> NifResult<Source<'_>> {
    Source::from_prevalidated_times(
        version,
        [h.as_slice(), c.as_slice(), s.as_slice(), d.as_slice()],
        anchors.as_slice(),
        step,
        model,
    )
    .ok_or(Error::BadArg)
}
