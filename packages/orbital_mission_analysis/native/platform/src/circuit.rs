//! Supported circuit steps only. A limit violation returns the untouched
//! prefix so the scalar callback can record the crossing and evidence.
use super::{power::Report, Stop};

use orbital_mission_analysis_battery_circuit as circuit;
use rustler::Decoder;
#[derive(rustler::NifMap)]
struct Input {
    z: Vec<f64>,
    t: Vec<f64>,
    u: Vec<f64>,
    entropy: Vec<f64>,
    reference: f64,
    rc: f64,
    r1: Vec<f64>,
    charge: Vec<f64>,
    discharge: Vec<f64>,
    q: f64,
    ns: f64,
    np: f64,
    min_v: f64,
    max_v: f64,
    charge_a: f64,
    discharge_a: f64,
    cw: (f64, f64),
    dw: (f64, f64),
    ec: f64,
    ed: f64,
    reserve: f64,
    temperature: Option<f64>,
}

pub(super) struct Cell {
    pack: Option<circuit::Pack>,
    temperature: Option<f64>,
}
impl<'a> Decoder<'a> for Cell {
    fn decode(term: rustler::Term<'a>) -> rustler::NifResult<Self> {
        let input = Input::decode(term)?;
        let pack = circuit::Pack::new(circuit::Cell {
            z: input.z,
            t: input.t,
            u: input.u,
            entropy: input.entropy,
            reference: input.reference,
            rc: input.rc,
            r1: input.r1,
            charge: input.charge,
            discharge: input.discharge,
            q: input.q,
            ns: input.ns,
            np: input.np,
            min_v: input.min_v,
            max_v: input.max_v,
            charge_a: input.charge_a,
            discharge_a: input.discharge_a,
            cw: input.cw,
            dw: input.dw,
            ec: input.ec,
            ed: input.ed,
            reserve: input.reserve,
        })
        // A structurally decodable cell can still fail numerical validation
        // (for example an underflowed RC time constant). Decline the prefix
        // so the scalar callback owns the domain outcome.
        .ok();
        Ok(Self {
            pack,
            temperature: input.temperature,
        })
    }
}
pub(super) type State = (f64, f64, f64, f64, f64);
#[derive(rustler::NifMap, Clone, Copy)]
pub(super) struct Batch {
    state: State,
    low: State,
    high: State,
    capability: Option<f64>,
    temperature_margin: Option<f64>,
    pub count: usize,
    pub last: f64,
    pub stop: Option<Stop>,
    pieces: (usize, usize, usize, usize),
    histogram: (usize, usize, usize, usize, usize),
}

impl Batch {
    pub fn new(state: State, last: f64) -> Self {
        Self {
            state,
            low: state,
            high: state,
            capability: None,
            temperature_margin: None,
            count: 0,
            last,
            stop: None,
            pieces: (0, 0, 0, 0),
            histogram: (0, 0, 0, 0, 0),
        }
    }
    fn commit(&mut self, next: State, end: f64) {
        self.state = next;
        self.low.0 = self.low.0.min(next.0);
        self.high.0 = self.high.0.max(next.0);
        self.low.1 = self.low.1.min(next.1);
        self.high.1 = self.high.1.max(next.1);
        self.high.2 = next.2;
        self.low.3 = self.low.3.min(next.3);
        self.high.3 = self.high.3.max(next.3);
        self.high.4 = next.4;
        self.count += 1;
        self.last = end;
    }
    pub fn advance(&mut self, c: &Cell, net: f64, end: f64, node: Option<f64>) -> Option<f64> {
        let dt = end - self.last;
        let x = c.supported(self.initial(), node, net, dt)?;
        self.accepted(&x, end);
        Some(x.heat_j / dt)
    }
}
impl Cell {
    pub(super) fn supported(
        &self,
        state: circuit::State,
        node: Option<f64>,
        net: f64,
        dt: f64,
    ) -> Option<circuit::Step> {
        orbital_mission_analysis_power_loop::supported_circuit(
            self.pack.as_ref(),
            state,
            node.or(self.temperature),
            net,
            dt,
        )
    }
}
impl Report for Batch {
    type Model = Cell;
    fn stop(&mut self, reason: Stop) {
        self.stop = Some(reason)
    }
    fn initial(&self) -> circuit::State {
        let (soc, polarization_v, throughput_ah, heat_j, curtailed_wh) = self.state;
        circuit::State {
            soc,
            polarization_v,
            throughput_ah,
            heat_j,
            curtailed_wh,
            unserved_wh: 0.,
        }
    }
    fn accepted(&mut self, x: &circuit::Step, end: f64) {
        let s = x.state;
        let next = (
            s.soc,
            s.polarization_v,
            s.throughput_ah,
            s.heat_j,
            s.curtailed_wh,
        );
        let (steps, cv) = (x.substeps, x.cv_substeps);
        if let (Some(margin), Some(capability)) =
            (x.discharge_temperature_margin_k, x.capability_margin_w)
        {
            self.temperature_margin = Some(self.temperature_margin.unwrap_or(margin).min(margin));
            self.capability = Some(self.capability.unwrap_or(capability).min(capability));
        }
        self.commit(next, end);
        match steps {
            1 => self.pieces.0 += 1,
            2..=8 => self.pieces.1 += 1,
            9..=32 => self.pieces.2 += 1,
            _ => self.pieces.3 += 1,
        }
        match cv {
            0 => self.histogram.0 += 1,
            1 => self.histogram.1 += 1,
            2..=8 => self.histogram.2 += 1,
            9..=32 => self.histogram.3 += 1,
            _ => self.histogram.4 += 1,
        }
    }
}
pub(crate) mod bus;
