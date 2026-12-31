//! Dated EME2000 arcs with the scalar ground reference outputs.
use super::fixture;
use orbital_astro_ephemeris::{
    Source, Tdb,
    third_body::{Body, ThirdBody},
};
use orbital_astro_forces::{Failure, Forces, Model, Plan};
use orbital_astro_numerical::{
    Cartesian, Cursor, Dynamics, Gravity, GravityError, ROW_BYTES, Settings, Stage,
};
use orbital_astro_surface_forces::{drag::*, pressure::*};
use orbital_trajectory::ephemeris::{Clock, Scale};
use std::cell::Cell;

const CLOCK: Clock = Clock::J2000(Scale::Tdb);
const VEHICLE: Cartesian = Cartesian {
    position_km: [7000., 0., 0.],
    velocity_km_s: [0., 7.55, 0.],
};
const EARTH: f64 = 6378.1363;
const GRAVITY: Gravity = Gravity {
    mu_km3_s2: 398_600.441_8,
    zonal: None,
};

fn drag() -> ExponentialDrag {
    ExponentialDrag::new(DragInputs {
        atmosphere: ExponentialAtmosphere {
            reference_altitude_km: 400.,
            reference_density_kg_m3: 3.89e-12,
            scale_height_km: 60.,
        },
        body_radius_km: EARTH,
        rotation_rad_s: 7.292115e-5,
        mass_kg: 250.,
        area_m2: 2.,
        cd: 2.2,
    })
    .unwrap()
}
fn pressure() -> CannonballPressure {
    CannonballPressure::new(PressureInputs {
        pressure_pa: 1361. / 299792458.,
        cr: 1.3,
        area_m2: 2.,
        mass_kg: 250.,
        au_km: 149597870.7,
        sun_radius_km: 695700.,
        earth_radius_km: EARTH,
    })
    .unwrap()
}
fn bodies(sources: &[(Source, f64)]) -> ThirdBody<'_> {
    ThirdBody::new(
        sources
            .iter()
            .map(|(source, gm)| Body {
                source,
                gm: *gm,
                gm_source: "gm_de440.tpc",
            })
            .collect(),
    )
    .unwrap()
}

struct Replay<'a> {
    forces: Forces<'a>,
    trace: &'a [Vec<f64>],
    index: Cell<usize>,
    sources: &'a [(Source, f64)],
    third: ThirdBody<'a>,
}

impl Replay<'_> {
    fn columns(&self, s: Stage, total: [f64; 3]) -> Vec<f64> {
        let t = Tdb(s.model_seconds);
        let r = s.state.position_km;
        let v = s.state.velocity_km_s;
        let sun = self.sources[0].0.position(t).unwrap();
        let mut values = vec![t.0];
        for triple in [
            r,
            v,
            sun,
            GRAVITY.acceleration(s).unwrap(),
            drag().acceleration(r, v).unwrap(),
            self.third.acceleration(t, r).unwrap(),
            pressure().acceleration(r, sun).unwrap(),
            total,
        ] {
            values.extend(triple);
        }

        values
    }
}

impl Dynamics for Replay<'_> {
    type Error = Failure;
    fn acceleration(&self, s: Stage) -> Result<[f64; 3], Failure> {
        let total = self.forces.acceleration(s)?;
        let i = self.index.get();
        self.index.set(i + 1);
        if !self.trace.is_empty() {
            let row = &self.trace[i];
            let values = self.columns(s, total);
            assert_eq!(
                values.iter().map(|x| x.to_bits()).collect::<Vec<_>>(),
                row.iter().map(|x| x.to_bits()).collect::<Vec<_>>(),
                "stage {i}"
            );
        }
        Ok(total)
    }
    fn switching_margins(&self, s: Stage) -> Result<Option<[f64; 3]>, Failure> {
        self.forces.switching_margins(s)
    }
}

pub fn run(input: &str, trace: &[Vec<f64>]) {
    let (sources, _) = fixture::read(input);
    let sun = &sources[0].0;
    let start = sun.metadata().lo;
    let models = vec![
        Model::Gravity(GRAVITY),
        Model::Drag(drag()),
        Model::Bodies(bodies(&sources)),
        Model::Pressure {
            law: pressure(),
            sun,
        },
    ];
    let plan = Plan::new(models, CLOCK, start).unwrap();
    assert!(plan.shared());
    assert_eq!(plan.slots(), 2);
    let forces = plan.bind(true).unwrap();
    let bad = Stage {
        model_seconds: start - 1.,
        state: Cartesian {
            position_km: [0.; 3],
            ..VEHICLE
        },
    };
    let direct = Plan::new(
        vec![Model::Gravity(GRAVITY), Model::Bodies(bodies(&sources))],
        CLOCK,
        start,
    )
    .unwrap();
    assert!(!direct.shared());
    assert_eq!(
        direct.bind(true).unwrap().acceleration(bad),
        Err(Failure::Gravity(GravityError::ZeroRadius))
    );
    assert!(matches!(
        forces.acceleration(bad),
        Err(Failure::Ephemeris(
            orbital_astro_ephemeris::Error::Coverage { target: 10, .. }
        ))
    ));
    let replay = Replay {
        forces,
        trace,
        index: Cell::new(0),
        sources: &sources,
        third: bodies(&sources),
    };
    // Replay fixed scalar stages separately from controller comparisons.
    let mut checked = 0;
    for line in include_str!("arc.csv").lines() {
        let row: Vec<f64> = line.split(',').map(|x| x.parse().unwrap()).collect();
        if !(start..=start + 6000.).contains(&row[0]) {
            continue;
        }
        let stage = Stage {
            model_seconds: row[0],
            state: Cartesian {
                position_km: row[1..4].try_into().unwrap(),
                velocity_km_s: row[4..7].try_into().unwrap(),
            },
        };
        let total = replay.forces.acceleration(stage).unwrap();
        let actual = replay.columns(stage, total);
        assert_eq!(actual.len(), row.len());
        for (j, (value, expected)) in actual.iter().zip(row).enumerate() {
            let floor = if j >= 19 { 2e-23 } else { 0. };
            assert!(
                (value - expected).abs() <= floor + 2e-13 * expected.abs(),
                "column {j}"
            );
        }
        checked += 1;
    }
    assert_eq!(checked, 4);
    let settings = Settings {
        max_step_s: 60.,
        retain_steps: 4096,
        ..Settings::default()
    };
    let mut arc = Cursor::new(replay, VEHICLE, start, 6000., settings, &[]).unwrap();
    let mut end = VEHICLE;
    for i in 0..=100 {
        end = arc.sample(f64::from(i) * 60.).unwrap();
    }
    let stats = arc.stats();
    assert_eq!(
        (
            stats.accepted,
            stats.rejected,
            stats.initial_rhs,
            stats.stage_rhs,
            stats.dense_rhs
        ),
        (107, 0, 2, 1332, 348)
    );
    let (contacts, reference) = if start == 0. {
        (
            [
                608.9517328521699,
                618.6843546157627,
                2661.183371634796,
                2670.933725936837,
            ],
            [
                6893.103424706756,
                1219.2960121578117,
                -0.0012583506744643072,
                -1.3137025046228734,
                7.434707380931643,
                7.412125414315483e-7,
            ],
        )
    } else {
        (
            [
                820498205.9520566,
                820498215.6853204,
                820500258.1101288,
                820500267.8611445,
            ],
            [
                6893.10408959437,
                1219.2921152135818,
                -0.0027387791982156763,
                -1.3136983576114392,
                7.434708145196215,
                1.5482343324129452e-6,
            ],
        )
    };
    let history = arc.history().unwrap();
    for contact in contacts {
        assert!(
            history
                .packed()
                .as_chunks::<ROW_BYTES>()
                .0
                .iter()
                .any(|row| {
                    let t = f64::from_le_bytes(row[8..16].try_into().unwrap());
                    (start + t - contact).abs() < 2e-6
                })
        );
    }
    for (i, x) in end
        .position_km
        .into_iter()
        .chain(end.velocity_km_s)
        .enumerate()
    {
        assert!((x - reference[i]).abs() < if i < 3 { 1e-6 } else { 1e-9 });
    }
    println!("TDB {start} at 6000 s: {end:?}, {stats:?}");
}

#[test]
#[ignore = "requires full scalar traces from the same math profile"]
fn full_trace() {
    let prefix = std::env::var("ARC_TRACE").unwrap();
    for (start, input) in [
        ("0", include_str!("0.txt")),
        ("820497600", include_str!("820497600.txt")),
    ] {
        let rows: Vec<Vec<f64>> = std::fs::read_to_string(format!("{prefix}.{start}"))
            .unwrap()
            .lines()
            .map(|line| line.split(',').map(|s| s.parse().unwrap()).collect())
            .collect();
        assert_eq!(rows.len(), 1682);
        run(input, &rows);
    }
}
