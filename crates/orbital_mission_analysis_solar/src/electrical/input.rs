use super::{Channel, Layout, Prepared, Strings};
use crate::{Error, Temperature};

/// One post-life cell model shared by all strings.
#[derive(Clone, Debug)]
pub struct Config {
    pub cell: CellReference,
    pub optics: Optics,
    pub channels: Vec<ChannelConfig>,
}

/// At reference irradiance, IL and Voc vary linearly with ΔT using the
/// supplied slopes. The per-cell modified ideality voltage a = n k T / q
/// scales as a_ref T / T_ref. At open circuit the saturation current is
/// (IL − Voc/Rsh) / (exp(Voc/a) − 1). The series resistance is per cell.
#[derive(Clone, Copy, Debug)]
pub struct CellReference {
    pub reference_k: f64,
    pub min_k: f64,
    pub max_k: f64,
    pub reference_w_m2: f64,
    pub photocurrent_a: f64,
    pub open_circuit_v: f64,
    pub modified_ideality_v: f64,
    pub photocurrent_a_per_k: f64,
    pub open_circuit_v_per_k: f64,
    pub series_ohm: f64,
    pub shunt_ohm: f64,
}

/// The dimensionless ASHRAE incidence modifier b gives projected irradiance
/// G max((1+b) cos θ − b, 0) before optical and bypass-group transmission.
#[derive(Clone, Copy, Debug)]
pub struct Optics {
    pub iam_b: f64,
    pub transmission: f64,
    pub max_group_w_m2: f64,
}
impl Optics {
    pub(super) fn projected(self, flux: f64, cosine: f64) -> f64 {
        flux * ((1. + self.iam_b) * cosine - self.iam_b).max(0.) * self.transmission
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Regulation {
    /// Fixed voltage uses unity tracking efficiency.
    Fixed { bus_v: f64 },
    Tracking {
        min_v: f64,
        max_v: f64,
        efficiency: f64,
    },
}

/// Absent caps use the ground model's finite ceiling of 10¹⁵ in W or A.
#[derive(Clone, Debug)]
pub struct ChannelConfig {
    pub regulation: Regulation,
    pub conversion_efficiency: f64,
    pub max_input_w: Option<f64>,
    pub max_output_w: Option<f64>,
    pub max_current_a: Option<f64>,
    pub strings: Vec<StringConfig>,
}

#[derive(Clone, Copy, Debug)]
pub struct BypassGroup {
    pub cells: usize,
    pub transmission: f64,
}

/// Ordered series groups on a zero-based panel. Parallel copies share wiring
/// and temperature. Supply harness resistance alone, even for one group.
#[derive(Clone, Debug)]
pub struct StringConfig {
    pub panel: usize,
    pub parallel: usize,
    pub groups: Vec<BypassGroup>,
    pub harness_ohm: f64,
    pub blocking_v: f64,
    pub bypass_v: f64,
    pub temperature: Temperature,
}

/// Single-cell values at operating temperature and reference irradiance.
/// At irradiance G, IL scales by G/G_ref and Rsh by G_ref/G.
#[derive(Clone, Copy, Debug)]
pub struct Junction {
    pub reference_w_m2: f64,
    pub photocurrent_a: f64,
    pub saturation_current_a: f64,
    pub modified_ideality_v: f64,
    pub shunt_ohm: f64,
}

/// Trusted, already conditioned string. Groups are (series cells, transmission).
/// Each conducting group contributes N(u − I R_cell), clamped at −V_bypass.
/// Subtract I R_string and V_block from the sum. For a single group R_string
/// already includes every cell and R_cell must be zero.
#[derive(Clone, Debug)]
pub struct OperatingString {
    pub panel: usize,
    pub parallel: usize,
    pub groups: Vec<(usize, f64)>,
    pub string_series_ohm: f64,
    pub cell_series_ohm: f64,
    pub blocking_v: f64,
    pub bypass_v: f64,
    pub junction: Junction,
}

/// Already conditioned channel. Equal voltage bounds select a fixed bus.
/// The supplied tracking factor is applied even at fixed voltage.
#[derive(Clone, Debug)]
pub struct OperatingChannel {
    pub min_v: f64,
    pub max_v: f64,
    pub tracking_efficiency: f64,
    pub conversion_efficiency: f64,
    pub max_input_w: f64,
    pub max_output_w: f64,
    pub max_current_a: f64,
    pub strings: Vec<OperatingString>,
}

impl CellReference {
    fn valid(self) -> bool {
        (100. ..=600.).contains(&self.min_k)
            && (self.min_k..=600.).contains(&self.max_k)
            && (self.min_k..=self.max_k).contains(&self.reference_k)
            && (100. ..=5000.).contains(&self.reference_w_m2)
            && (1. ..=1e8).contains(&self.shunt_ohm)
            && (0. ..=100.).contains(&self.series_ohm)
            && (0.001..=2.).contains(&self.modified_ideality_v)
            && (0. ..=100.).contains(&self.photocurrent_a)
            && (0. ..=10.).contains(&self.open_circuit_v)
            && (-1. ..=1.).contains(&self.photocurrent_a_per_k)
            && (-0.1..=0.1).contains(&self.open_circuit_v_per_k)
    }
    pub(super) fn translate(self, t: f64) -> Result<Junction, Error> {
        if !(self.min_k..=self.max_k).contains(&t) {
            return Err(Error::Envelope);
        }
        let dt = t - self.reference_k;
        let a = self.modified_ideality_v * t / self.reference_k;
        let il = self.photocurrent_a + self.photocurrent_a_per_k * dt;
        let voc = self.open_circuit_v + self.open_circuit_v_per_k * dt;
        if !(il - voc / self.shunt_ohm > 1e-8 && (1. ..=150.).contains(&(voc / a))) {
            return Err(Error::Configuration);
        }
        Ok(Junction {
            photocurrent_a: il,
            saturation_current_a: (il - voc / self.shunt_ohm) / ((voc / a).exp() - 1.),
            modified_ideality_v: a,
            reference_w_m2: self.reference_w_m2,
            shunt_ohm: self.shunt_ohm,
        })
    }
}

fn series(single_group: Option<usize>, harness: f64, cell: f64) -> (f64, f64) {
    match single_group {
        Some(cells) => (harness + cells as f64 * cell, 0.),
        None => (harness, cell),
    }
}

impl StringConfig {
    fn resistance(&self, cell_series_ohm: f64) -> (f64, f64) {
        let single = match self.groups.as_slice() {
            [g] => Some(g.cells),
            _ => None,
        };
        series(single, self.harness_ohm, cell_series_ohm)
    }
    fn valid(&self, panels: usize, cell_series_ohm: f64) -> bool {
        self.panel < panels
            && (1..=10000).contains(&self.parallel)
            && (1..=8).contains(&self.groups.len())
            && self.groups.iter().all(|g| {
                (1..=if self.groups.len() == 1 { 2048 } else { 256 }).contains(&g.cells)
                    && (0. ..=1.).contains(&g.transmission)
            })
            && self.harness_ohm >= 0.
            && self.resistance(cell_series_ohm).0 <= 204900.
            && (0. ..=10.).contains(&self.blocking_v)
            && (0. ..=10.).contains(&self.bypass_v)
    }
    fn prepare(self, cell: CellReference) -> Result<Layout, Error> {
        cell.translate(cell.min_k)?;
        let upper = cell.translate(cell.max_k)?;
        let (node, junction) = match self.temperature {
            Temperature::Fixed { kelvin } => (None, cell.translate(kelvin)?),
            Temperature::Node(i) => (Some(i), upper),
        };
        let (r, rs) = self.resistance(cell.series_ohm);
        let groups: Vec<_> = self
            .groups
            .into_iter()
            .map(|g| (g.cells, g.transmission))
            .collect();
        Ok(Layout {
            panel: self.panel,
            count: self.parallel,
            groups,
            r,
            rs,
            block: self.blocking_v,
            bypass: self.bypass_v,
            junction,
            node,
        })
    }
}
impl ChannelConfig {
    fn valid(&self, panels: usize, cell_series_ohm: f64) -> bool {
        let valid_voltage = match self.regulation {
            Regulation::Fixed { bus_v } => bus_v > 0. && bus_v <= 1e6,
            Regulation::Tracking {
                min_v,
                max_v,
                efficiency,
            } => min_v >= 0. && min_v < max_v && max_v <= 1e6 && (0. ..=1.).contains(&efficiency),
        };
        valid_voltage
            && (0. ..=1.).contains(&self.conversion_efficiency)
            && [self.max_input_w, self.max_output_w, self.max_current_a]
                .into_iter()
                .flatten()
                .all(|v| (0. ..=1e15).contains(&v))
            && !self.strings.is_empty()
            && self
                .strings
                .iter()
                .all(|s| s.valid(panels, cell_series_ohm))
    }
    fn prepare(self, cell: CellReference) -> Result<Channel, Error> {
        let (lo, hi, tracking) = match self.regulation {
            Regulation::Fixed { bus_v } => (bus_v, bus_v, 1.),
            Regulation::Tracking {
                min_v,
                max_v,
                efficiency,
            } => (min_v, max_v, efficiency),
        };
        Ok(Channel {
            lo,
            hi,
            tracking,
            eff: self.conversion_efficiency,
            input: self.max_input_w.unwrap_or(1e15),
            output: self.max_output_w.unwrap_or(1e15),
            amps: self.max_current_a.unwrap_or(1e15),
            strings: Strings(
                self.strings
                    .into_iter()
                    .map(|s| s.prepare(cell))
                    .collect::<Result<_, _>>()?,
            ),
        })
    }
}
impl Config {
    pub(crate) fn prepare(self, panels: usize) -> Result<Prepared, Error> {
        if !(self.cell.valid()
            && (0. ..=1.).contains(&self.optics.iam_b)
            && (0. ..=1.).contains(&self.optics.transmission)
            && (100. ..=10000.).contains(&self.optics.max_group_w_m2)
            && (1..=8).contains(&self.channels.len())
            && self
                .channels
                .iter()
                .map(|ch| ch.strings.len())
                .sum::<usize>()
                <= 16
            && self
                .channels
                .iter()
                .all(|ch| ch.valid(panels, self.cell.series_ohm)))
        {
            return Err(Error::Configuration);
        }
        Ok(Prepared {
            cell: self.optics,
            channels: self
                .channels
                .into_iter()
                .map(|c| c.prepare(self.cell))
                .collect::<Result<_, _>>()?,
        })
    }
}

impl From<OperatingString> for Layout {
    fn from(s: OperatingString) -> Self {
        Self {
            panel: s.panel,
            count: s.parallel,
            groups: s.groups,
            r: s.string_series_ohm,
            rs: s.cell_series_ohm,
            block: s.blocking_v,
            bypass: s.bypass_v,
            junction: s.junction,
            node: None,
        }
    }
}
impl From<OperatingChannel> for Channel {
    fn from(c: OperatingChannel) -> Self {
        Self {
            lo: c.min_v,
            hi: c.max_v,
            tracking: c.tracking_efficiency,
            eff: c.conversion_efficiency,
            input: c.max_input_w,
            output: c.max_output_w,
            amps: c.max_current_a,
            strings: Strings(c.strings.into_iter().map(Into::into).collect()),
        }
    }
}

impl Strings {
    /// Reuse a source's conditioned diode values with replacement copy wiring.
    /// The caller decides whether to collapse equally lit groups.
    #[inline]
    pub fn regroup(
        &mut self,
        source: &Layout,
        parallel: usize,
        groups: Vec<(usize, f64)>,
        harness_ohm: f64,
        cell_series_ohm: f64,
    ) {
        let single = match groups.as_slice() {
            [(n, _)] => Some(*n),
            _ => None,
        };
        let (r, rs) = series(single, harness_ohm, cell_series_ohm);
        self.0.push(Layout {
            count: parallel,
            groups,
            r,
            rs,
            ..*source
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn single_group_folds_cell_resistance_once() {
        let (r, rs) = series(Some(16), 0.08, 0.08);
        assert_eq!(r.to_bits(), (0.08_f64 + 16. * 0.08).to_bits());
        assert_eq!(rs.to_bits(), 0_f64.to_bits());
        let (r, rs) = series(None, 0.08, 0.08);
        assert_eq!(r.to_bits(), 0.08_f64.to_bits());
        assert_eq!(rs.to_bits(), 0.08_f64.to_bits());
    }
}
