//! A downstream caller can supply an orbit without importing a ground adapter.
use orbital_events_access::{Anchor, Anchors};
use orbital_trajectory::{Source, ephemeris::*, reference_arc::ReferenceArc};

const UTC: Clock = Clock::J2000(Scale::Utc);
const FRAME: Frame = Frame::Eme2000;

fn sweep<E: Ephemeris>(orbit: &E, clock: Clock) -> Result<Vec<Position>, OrbitError> {
    orbit.domain().bind(FRAME, clock)?;
    [0., 2.5, 5.]
        .into_iter()
        .map(|t| orbit.position_at(Epoch::native(t)?))
        .collect()
}

fn speeds<E: StateEphemeris>(orbit: &E, clock: Clock) -> Result<Vec<f64>, OrbitError> {
    orbit.domain().bind(FRAME, clock)?;
    [0., 2.5, 5.]
        .into_iter()
        .map(|t| {
            let [x, y, z] = orbit.state_at(Epoch::native(t)?)?.velocity_km_s;
            Ok(x.hypot(y).hypot(z))
        })
        .collect()
}

// Straight-line test motion, with no claim of gravitational propagation.
struct Track;
impl Ephemeris for Track {
    fn domain(&self) -> Domain {
        Domain {
            frame: FRAME,
            clock: UTC,
            span: Span {
                start: Epoch::native(0.).unwrap(),
                end: Epoch::native(10.).unwrap(),
                include_start: true,
                include_end: true,
            },
        }
    }
    fn position_at(&self, epoch: Epoch) -> Result<Position, OrbitError> {
        let t = epoch.projected(UTC)?;
        if !(0.0..=10.).contains(&t) {
            return Err(OrbitError::OutsideSpan(epoch));
        }
        Ok(Position {
            epoch,
            position_km: [7000., 7. * t, 0.],
        })
    }
}
impl StateEphemeris for Track {
    fn state_at(&self, at: Epoch) -> Result<State, OrbitError> {
        Ok(State {
            position: self.position_at(at)?,
            velocity_km_s: [0., 7., 0.],
        })
    }
}

// A position observation at a single epoch has no velocity estimate. This
// provider has three observations and refuses every other coordinate.
struct Observations;
impl Ephemeris for Observations {
    fn domain(&self) -> Domain {
        Domain {
            span: Span {
                end: Epoch::native(5.).unwrap(),
                ..Track.domain().span
            },
            ..Track.domain()
        }
    }
    fn position_at(&self, epoch: Epoch) -> Result<Position, OrbitError> {
        let y = match epoch.projected(UTC)? {
            0. => 0.,
            2.5 => 17.5,
            5. => 35.,
            t if (0.0..=5.).contains(&t) => return Err(OrbitError::Gap(epoch)),
            _ => return Err(OrbitError::OutsideSpan(epoch)),
        };
        Ok(Position {
            epoch,
            position_km: [7000., y, 0.],
        })
    }
}

fn verify<E: StateEphemeris>(orbit: &E, clock: Clock) -> Result<(), OrbitError> {
    let positions = sweep(orbit, clock)?;
    let speed = speeds(orbit, clock)?;
    for (i, p) in positions.iter().enumerate() {
        assert_eq!(p.position_km, [7000., 17.5 * i as f64, 0.]);
        assert_eq!(speed[i], 7.);
    }
    Ok(())
}

fn bytes(values: &[f64]) -> Vec<u8> {
    values.iter().flat_map(|x| x.to_ne_bytes()).collect()
}

fn main() -> Result<(), OrbitError> {
    let knots = [[7000., 0., 0., 0., 7., 0.], [7000., 70., 0., 0., 7., 0.]];
    let member = ReferenceArc::new(&knots, [0., 1., 0.], FRAME, Clock::Local)?;
    verify(&member, Clock::Local)?;
    assert_eq!(sweep(&member, UTC), Err(OrbitError::Mismatch));
    let rows = [0, 10].map(|sec| Anchor {
        epoch: Instant { sec, fs: 0 },
        position_km: [7000., 7. * sec as f64, 0.],
        velocity_km_s: [0., 7., 0.],
    });
    verify(&Anchors::new(&rows, FRAME, UTC)?, UTC)?;

    // Minimal environment rows for the ground timeline constructor. Orbit
    // queries use only anchors and the specified cubic reconstruction.
    let header = bytes(&[0., 100., 10., 1., 0., 0., 0., 1., 0., 0., 0., 1.]);
    let sun = bytes(&[0., 1., 0., 0., 10., 1., 0., 0.]);
    let data = bytes(&[
        0., 7000., 0., 0., 0., 7., 0., 10., 7000., 70., 0., 0., 7., 0.,
    ]);
    let source = Source::new(
        1,
        [&header, &[0; 144], &sun, &[0; 80]],
        &data,
        10.,
        (1, 0., 0.),
    )
    .unwrap();
    verify(&source, UTC)?;
    verify(&Track, UTC)?;
    assert_eq!(sweep(&Observations, UTC)?, sweep(&Track, UTC)?);
    assert!(matches!(
        Observations.position_at(Epoch::native(1.)?),
        Err(OrbitError::Gap(_))
    ));
    Ok(())
}
