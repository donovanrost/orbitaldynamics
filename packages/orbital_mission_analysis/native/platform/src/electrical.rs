//! Decode the existing platform maps once per replay.
pub(crate) mod shadow;
use core::Strings;
pub(crate) use core::{root, Field};
use orbital_mission_analysis_solar::electrical as core;
use rustler::{Decoder, NifMap, NifResult, Term};
#[derive(NifMap, Clone)]
struct WireArray {
    cell: Cell,
    channels: Vec<Channel>,
}
#[derive(NifMap, Clone)]
struct Cell {
    b: f64,
    optical: f64,
    limit: f64,
}
#[derive(NifMap, Clone)]
struct Channel {
    lo: f64,
    hi: f64,
    tracking: f64,
    eff: f64,
    input: f64,
    output: f64,
    amps: f64,
    strings: Vec<WireLayout>,
}
#[derive(NifMap, Clone)]
struct WireLayout {
    panel: usize,
    count: usize,
    groups: Vec<(usize, f64)>,
    r: f64,
    rs: f64,
    block: f64,
    bypass: f64,
    reference: f64,
    il: f64,
    i0: f64,
    shunt: f64,
    a: f64,
}
#[derive(NifMap, Clone)]
struct WireDirect {
    cell: Cell,
    strings: Vec<WireLayout>,
}
impl From<WireArray> for core::Prepared {
    fn from(v: WireArray) -> Self {
        Self::from_operating(
            v.cell.into(),
            v.channels.into_iter().map(Into::into).collect(),
        )
    }
}

#[derive(Clone)]
pub(crate) struct Array(core::Prepared);
impl<'a> Decoder<'a> for Array {
    fn decode(t: Term<'a>) -> NifResult<Self> {
        Ok(Self(WireArray::decode(t)?.into()))
    }
}
impl std::ops::Deref for Array {
    type Target = core::Prepared;
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}
impl std::ops::DerefMut for Array {
    fn deref_mut(&mut self) -> &mut Self::Target {
        &mut self.0
    }
}
impl From<Cell> for core::Optics {
    fn from(v: Cell) -> Self {
        Self {
            iam_b: v.b,
            transmission: v.optical,
            max_group_w_m2: v.limit,
        }
    }
}
impl From<Channel> for core::OperatingChannel {
    fn from(v: Channel) -> Self {
        Self {
            min_v: v.lo,
            max_v: v.hi,
            tracking_efficiency: v.tracking,
            conversion_efficiency: v.eff,
            max_input_w: v.input,
            max_output_w: v.output,
            max_current_a: v.amps,
            strings: v.strings.into_iter().map(Into::into).collect(),
        }
    }
}
impl From<WireLayout> for core::OperatingString {
    fn from(v: WireLayout) -> Self {
        Self {
            panel: v.panel,
            parallel: v.count,
            groups: v.groups,
            string_series_ohm: v.r,
            cell_series_ohm: v.rs,
            blocking_v: v.block,
            bypass_v: v.bypass,
            junction: core::Junction {
                reference_w_m2: v.reference,
                photocurrent_a: v.il,
                saturation_current_a: v.i0,
                shunt_ohm: v.shunt,
                modified_ideality_v: v.a,
            },
        }
    }
}
impl From<WireDirect> for core::Direct {
    fn from(v: WireDirect) -> Self {
        Self::from_operating(
            v.cell.into(),
            v.strings.into_iter().map(Into::into).collect(),
        )
    }
}

#[derive(Clone)]
pub(crate) struct Direct(core::Direct);
impl<'a> Decoder<'a> for Direct {
    fn decode(t: Term<'a>) -> NifResult<Self> {
        Ok(Self(WireDirect::decode(t)?.into()))
    }
}
impl std::ops::Deref for Direct {
    type Target = core::Direct;
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}
impl std::ops::DerefMut for Direct {
    fn deref_mut(&mut self) -> &mut Self::Target {
        &mut self.0
    }
}
