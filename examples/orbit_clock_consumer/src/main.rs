//! Date a reference orbit from a recorded estimate's validity window.
use denbora::{Error as TimeError, Gps, Tt};
use orbita::*;
use orbital_foundation_estimate_tag::{Gps as NavGps, Quality, Source};
use orbital_orientation::{Epoch, Instant, Leaps, Records, Scale};
use orbital_trajectory::ephemeris::Clock;

// The runner stages the maneuver example's reader and the recorded replay inputs.
mod navigation {
    include!("navigation.rs");
}

fn epoch((sec, fs): (i64, i64), scale: Scale) -> Epoch {
    Epoch {
        label: Instant { sec, fs },
        scale,
    }
}

fn check_readers(tai: Tai) {
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let atomic = epoch(tai.parts(), Scale::Tai);
    let terrestrial = epoch(Tt::from_tai(tai).unwrap().parts(), Scale::Tt);
    assert_eq!(atomic.convert(Scale::Tt, &leaps).unwrap(), terrestrial);
    assert_eq!(terrestrial.convert(Scale::Tai, &leaps).unwrap(), atomic);
    for input in [atomic, terrestrial] {
        let clock = Clock::J2000(input.scale);
        let query = clock.split(input.label).unwrap();
        assert_eq!(query.dated(clock).unwrap(), input.label);
    }
}

fn navigation_time(tai: Tai) -> Result<NavGps, TimeError> {
    Ok(NavGps(Gps::from_tai(tai)?.nanoseconds()?))
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let noon = Tt::new(0, 0)?.tai()?;
    assert_eq!(noon.parts(), (-33, 816_000_000_000_000));
    check_readers(noon);
    let week_zero = Gps::new(-630_763_200, 0)?;
    assert_eq!(week_zero.tai()?.parts(), (-630_763_181, 0));
    check_readers(week_zero.tai()?);

    // Orientation checks inputs. Its output can exceed the next reader's bound.
    let leaps = Leaps::new(Records::new(&[])).unwrap();
    let outside = epoch(Tai::MAX.parts(), Scale::Tai)
        .convert(Scale::Tt, &leaps)
        .unwrap();
    assert!(Clock::J2000(Scale::Tt).split(outside.label).is_err());
    assert_eq!(Tt::from_tai(Tai::MAX), Err(TimeError::Range));

    let events = navigation::inputs();
    let nav = navigation::replay(&events[..2]);
    let tag = nav.tag();
    assert_eq!(tag.source, Source::RecordedEstimate);
    assert_eq!(tag.quality, Quality::Valid);
    let sample = Gps::from_nanoseconds(tag.sample.0);
    let expiry = Gps::from_nanoseconds(tag.valid_through.0);
    // GPS week 2400, Tuesday 00:00:18 at initialization, then a minute to the fix.
    assert_eq!(
        sample.since(week_zero),
        Interval::from_seconds(2400 * 604_800 + 172_818 + 60)?
    );
    assert_eq!(expiry.since(sample), Interval::from_seconds(300)?);
    let start = sample.tai()?;
    let stop = expiry.tai()?;
    assert_eq!(start.parts(), (820_929_697, 0));
    check_readers(start);
    check_readers(stop);
    check_readers(stop.checked_add(Interval::from_femtoseconds(1)?)?);

    // Only the dates come from navigation. The recorded estimate's axes
    // differ from GCRF, so supply an independent circular reference state.
    let model = PointMass::from_km3_per_s2(398_600.441_8)?;
    let speed = (model.km3_per_s2() / 7000.).sqrt();
    let initial = At {
        frame: Frame(EarthCentre, Gcrf),
        stamp: Stamp {
            epoch: start,
            context: Context(17),
        },
        value: State {
            position: Position::from_km([7000., 0., 0.]).unwrap(),
            velocity: Velocity::from_km_per_s([0., speed, 0.]).unwrap(),
        },
    };
    let orbit = Orbit::new(model, initial)?;
    let end = orbit.propagate(Run(1), stop)?;
    end.check(Run(1), &orbit, stop)?;
    let accepted = end.state().stamp.epoch;
    assert_eq!(accepted, stop);
    assert_eq!(navigation_time(accepted)?, tag.valid_through);
    for (ns, covered) in [(-1, true), (0, true), (1, false)] {
        let at = accepted.checked_add(Interval::from_femtoseconds(ns * 1_000_000)?)?;
        assert_eq!(tag.covers(navigation_time(at)?), covered);
    }
    let finer = accepted.checked_add(Interval::from_femtoseconds(1)?)?;
    assert_eq!(navigation_time(finer), Err(TimeError::Precision));
    println!(
        "Recorded GPS expiry {:?}, reference TAI stop {:?}",
        tag.valid_through,
        accepted.parts()
    );
    Ok(())
}
