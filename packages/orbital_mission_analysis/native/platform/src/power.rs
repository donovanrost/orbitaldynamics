//! ABI 11 selects the supported prefix. A scalar callback owns the first
//! refused interval. Update wire reports only for committed steps.
use super::{circuit, electrical, geometry, grid, motion, Model, Panel, Source, Stop};
use orbital_mission_analysis_battery_circuit as pack;
use orbital_mission_analysis_power_balance as balance;
use orbital_mission_analysis_power_loop::{
    Error, Forcing, Generation, Interval, Replay, Span, Storage,
};
use orbital_trajectory::ephemeris::{Ephemeris, Epoch};
use orbital_trajectory::Geometry;

pub(super) type Pose = (Vec<Panel>, Option<motion::Command>);

pub(super) struct Panels<'a> {
    pub source: Source<'a>,
    pub model: &'a Model,
    pub pose: Pose,
}

impl Panels<'_> {
    fn geometry(&self, t: f64) -> Option<Geometry> {
        geometry(
            self.source.position_at(Epoch::native(t).ok()?).ok()?.position_km,
            self.source.sun_position(t)?,
            self.model.radii,
        )
    }

    fn rotation(&self, t: f64) -> Option<Option<motion::Rotation>> {
        Some(match self.pose.1 {
            Some(cmd) => Some(motion::rotation(cmd, t)?),
            None => None,
        })
    }

    // Only the unshaded entries preflight the whole span.
    pub fn covered(&self, span: grid::Span) -> bool {
        (1..=32).contains(&self.pose.0.len())
            && span.0 >= self.source.first()
            && span.1 <= self.source.last()
    }
}

pub(super) enum Refusal {
    Abort,
    SolarInput,
}

impl Generation<()> for Panels<'_> {
    type Reading = f64;
    type Error = Refusal;
    fn generate(&mut self, span: Span, _: &()) -> Result<f64, Refusal> {
        let g = self.geometry(span.midpoint_s).ok_or(Refusal::SolarInput)?;
        let visible = g.visible();
        let rotation = self.rotation(span.midpoint_s).ok_or(Refusal::SolarInput)?;
        self.model
            .panel_watts(&g, visible, &self.pose.0, rotation)
            .ok_or(Refusal::SolarInput)
    }
    fn watts(w: &f64) -> f64 {
        *w
    }
}

struct Shadow {
    scene: electrical::shadow::Scene,
    sample: electrical::shadow::Sample,
    shaded: electrical::Array,
    partial: usize,
}

pub(super) struct Regulated<'a> {
    panels: Panels<'a>,
    array: electrical::Array,
    field: electrical::Field,
    shadow: Option<Shadow>,
}

impl<'a> Regulated<'a> {
    pub fn new(
        panels: Panels<'a>,
        array: electrical::Array,
        scene: Option<electrical::shadow::Scene>,
    ) -> Self {
        let shadow = scene.map(|scene| Shadow {
            scene,
            sample: Default::default(),
            shaded: array.clone(),
            partial: 0,
        });
        Self {
            panels,
            array,
            field: Default::default(),
            shadow,
        }
    }

    pub fn finish<R>(self, report: R) -> (R, Vec<f64>, usize) {
        match self.shadow {
            Some(s) => (report, s.scene.seconds, s.partial),
            None => (report, vec![], 0),
        }
    }
}

impl Generation<()> for Regulated<'_> {
    type Reading = f64;
    type Error = Refusal;
    fn generate(&mut self, span: Span, _: &()) -> Result<f64, Refusal> {
        let t = span.midpoint_s;
        let p = &self.panels;
        // Shaded lookup and wiring failures decline the entire batch. A
        // conversion failure in either path returns the completed prefix.
        let (g, visible, rotation, active) = if let Some(s) = &mut self.shadow {
            let g = p.geometry(t).ok_or(Refusal::Abort)?;
            let rotation = p.rotation(t).ok_or(Refusal::Abort)?;
            let visible = g.visible();
            s.scene
                .sample(g.ray, rotation, visible > 0., &mut s.sample)
                .ok_or(Refusal::Abort)?;
            let active = if s.sample.clear() {
                &self.array
            } else {
                s.sample
                    .array(&s.scene, &self.array, &mut s.shaded)
                    .ok_or(Refusal::Abort)?;
                &s.shaded
            };
            (g, visible, rotation, active)
        } else {
            let g = p.geometry(t).ok_or(Refusal::SolarInput)?;
            let visible = g.visible();
            let rotation = p.rotation(t).ok_or(Refusal::SolarInput)?;
            (g, visible, rotation, &self.array)
        };
        active
            .evaluate(
                p.model.flux(g.range) * visible,
                g.ray,
                &p.pose.0,
                rotation,
                &mut self.field,
            )
            .ok_or(Refusal::SolarInput)
    }
    fn watts(w: &f64) -> f64 {
        *w
    }
    fn commit(&mut self, span: Span, _: &f64) {
        if let Some(s) = &mut self.shadow {
            s.partial += s.scene.commit(&s.sample, span.duration_s()) as usize;
        }
    }
}

impl Storage for Model {
    type State = balance::State;
    type Step = balance::Step;
    type Error = ();
    type Evidence = ();
    #[inline(always)]
    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, ()> {
        self.supported(state, f.net_w().ok_or(())?, f.span.duration_s())
            .ok_or(())
    }
    fn state(x: &Self::Step) -> Self::State {
        x.state
    }
}

impl Storage for circuit::Cell {
    type State = pack::State;
    type Step = pack::Step;
    type Error = ();
    type Evidence = ();
    #[inline(always)]
    fn step(&self, state: Self::State, f: Forcing) -> Result<Self::Step, ()> {
        self.supported(
            state,
            f.temperature_k,
            f.net_w().ok_or(())?,
            f.span.duration_s(),
        )
        .ok_or(())
    }
    fn state(x: &Self::Step) -> Self::State {
        pack::State {
            unserved_wh: 0.,
            ..x.state
        }
    }
    fn heat_j(x: &Self::Step) -> Option<f64> {
        Some(x.heat_j)
    }
}

pub(super) trait Report {
    type Model: Storage<Error = ()>;
    fn initial(&self) -> <Self::Model as Storage>::State;
    fn accepted(&mut self, step: &<Self::Model as Storage>::Step, end: f64);
    fn stop(&mut self, reason: Stop);
}

pub(super) fn prefix<R: Report, G: Generation<(), Error = Refusal>>(
    generation: &mut G,
    times: &[f64],
    loads: (f64, f64),
    (storage, mut report): (&R::Model, R),
) -> Option<R> {
    let rows = times.windows(2).map(|w| Interval {
        start_s: w[0],
        end_s: w[1],
        input: (),
        load_w: Some(loads.0),
        phase_w: Some(loads.1),
        temperature_k: None,
    });
    let mut replay = Replay::new(storage, report.initial());
    let result = replay.replay(generation, rows, |_, span, _, step| {
        report.accepted(step, span.end_s)
    });
    match result {
        Ok(()) => {}
        Err(Error::Generation(Refusal::Abort)) => return None,
        Err(Error::Generation(Refusal::SolarInput)) => report.stop(Stop::SolarInput),
        Err(Error::Storage(())) => report.stop(Stop::BatteryCheck),
        Err(Error::EpochResolution | Error::Timeline) => report.stop(Stop::EpochResolution),
    }
    Some(report)
}
