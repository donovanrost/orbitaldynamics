//! Compare public host APIs against split epochs and the clock-only bridge.
mod navigation;
use chronology_study::{Error, atomic::TaiFs};
use hifitime::{Duration, Epoch as Hifi};
use orbital_orientation::{Epoch, Instant, Leap, Leaps, OrientationError, Records, Scale};
use orbital_trajectory::ephemeris::{self, Clock, OrbitError};

const FS: i128 = 1_000_000_000_000_000;
const NS: i128 = 1_000_000_000;
const MIDNIGHT: i64 = 536_500_800;

fn epoch(scale: Scale, sec: i64, fs: i64) -> Epoch {
    Epoch {
        scale,
        label: Instant { sec, fs },
    }
}

fn total(t: Instant) -> i128 {
    i128::from(t.sec) * FS + i128::from(t.fs)
}

fn coordinates() {
    let clock = Clock::J2000(Scale::Tai);
    let base = Instant {
        sec: MIDNIGHT,
        fs: 0,
    };
    let next = Instant { fs: 1, ..base };
    let a = clock.split(base).unwrap();
    let b = clock.split(next).unwrap();
    assert_eq!(a.coordinate_s(), b.coordinate_s());
    assert_eq!(b.original(clock), Ok(Some(next)));
    assert!(matches!(b.projected(clock), Err(OrbitError::Resolution(_))));
    assert!(matches!(b.dated(Clock::Local), Err(OrbitError::Mismatch)));
    assert_eq!(ephemeris::gap(base, next), Some(1e-15));
    let relative = Clock::Relative {
        zero: base,
        scale: Scale::Tai,
    };
    assert_eq!(relative.split(next).unwrap().projected(relative), Ok(1e-15));
    assert!(matches!(b.original(relative), Err(OrbitError::Mismatch)));
    assert!(clock.split(Instant { sec: 0, fs: -1 }).is_err());
    assert_eq!(
        ephemeris::instant(-0.5e-15).unwrap(),
        Instant {
            sec: -1,
            fs: FS as i64 - 1
        }
    );
    assert_eq!(
        ephemeris::instant(0.5e-15).unwrap(),
        Instant { sec: 0, fs: 1 }
    );
    assert!(ephemeris::shifted(base, f64::NAN).is_err());
    for s in [-(1_i64 << 52), 1_i64 << 52] {
        assert!(clock.split(Instant { sec: s, fs: 0 }).is_ok());
        assert!(
            clock
                .split(Instant {
                    sec: s + s.signum(),
                    fs: 0
                })
                .is_err()
        );
        assert!(matches!(
            TaiFs(i128::from(s) * FS).split(),
            Err(Error::Range)
        ));
    }

    // Check the external origin independently of the integer bridge.
    let origin = Hifi::from_gregorian_tai_at_noon(2000, 1, 1).to_tai_duration();
    assert_eq!(origin.total_nanoseconds(), 3_155_716_800 * NS);
    for fs in [
        -FS - 1,
        -1_500_000,
        -1_000_000,
        -1,
        0,
        1,
        499_999,
        500_000,
        999_999,
        1_000_000,
        total(next),
    ] {
        let t = TaiFs(fs);
        let pair = t.split().unwrap();
        assert_eq!(pair.restore(), t);
        if fs % 1_000_000 == 0 {
            let d = pair.exact_epoch().unwrap().to_tai_duration();
            assert_eq!((d - origin).total_nanoseconds(), fs / 1_000_000);
        } else {
            assert!(matches!(pair.exact_epoch(), Err(Error::Precision)));
            assert_eq!(t.gps(), Err(Error::Precision));
        }
    }
    for limit in [Duration::MIN, Duration::MAX] {
        let ns = limit.total_nanoseconds();
        let edge = TaiFs((ns - origin.total_nanoseconds()) * 1_000_000);
        assert_eq!(edge.split().unwrap().restore(), edge);
        assert_eq!(
            Duration::from_total_nanoseconds(ns + ns.signum()).total_nanoseconds(),
            ns
        );
        assert!(matches!(
            TaiFs(edge.0 + ns.signum()).split(),
            Err(Error::Range)
        ));
        println!("duration limit {ns} ns");
    }
    for fs in [i128::MIN, i128::MAX] {
        assert!(matches!(TaiFs(fs).split(), Err(Error::Range)));
    }
}

fn publication() -> Vec<Leap> {
    // The driver checks the digest before any parsing. Only the modern rows are used.
    include_str!("../Leap_Second.dat")
        .lines()
        .filter(|s| !s.trim().is_empty() && !s.starts_with('#'))
        .rev()
        .map(|s| {
            let mut cols = s.split_whitespace();
            let mjd: i64 = cols
                .next()
                .unwrap()
                .strip_suffix(".0")
                .unwrap()
                .parse()
                .unwrap();
            let offset = cols.last().unwrap().parse().unwrap();
            Leap::new((mjd - 51544) * 86400 - 43200, offset).unwrap()
        })
        .collect()
}

fn civil(leaps: &Leaps) {
    let utc = |sec| epoch(Scale::Utc, sec, 0);
    let before = utc(MIDNIGHT - 1);
    let after = utc(MIDNIGHT);
    assert_eq!(ephemeris::gap(before.label, after.label), Some(1.));
    assert_eq!(after.elapsed_fs(before, leaps), Ok(2 * FS));
    assert_eq!(
        before.convert(Scale::Tai, leaps).unwrap().label.sec,
        MIDNIGHT + 35
    );
    assert_eq!(
        after.convert(Scale::Tai, leaps).unwrap().label.sec,
        MIDNIGHT + 37
    );
    for t in [before, after] {
        assert_eq!(
            t.convert(Scale::Tai, leaps)
                .unwrap()
                .convert(Scale::Utc, leaps),
            Ok(t)
        );
    }
    let empty = Leaps::new(Records::new(&[])).unwrap();
    assert_eq!(
        before.convert(Scale::Tai, &empty),
        Err(OrientationError::LeapCoverage)
    );
    let inserted = epoch(Scale::Tai, MIDNIGHT + 36, 1);
    assert_eq!(
        inserted.convert(Scale::Utc, leaps),
        Err(OrientationError::CivilDiscontinuity)
    );
    let saved = TaiFs(total(inserted.label));
    assert_eq!(saved.split().unwrap().restore(), saved);
    println!(
        "ground inserted {} {}",
        inserted.label.sec, inserted.label.fs
    );

    let last = Hifi::maybe_from_gregorian_utc(2016, 12, 31, 23, 59, 59, 0).unwrap();
    let extra = Hifi::maybe_from_gregorian_utc(2016, 12, 31, 23, 59, 60, 0).unwrap();
    let next = Hifi::from_gregorian_utc_at_midnight(2017, 1, 1);
    assert_eq!(last.to_tai_duration(), extra.to_tai_duration());
    assert_eq!(extra.to_gregorian_utc(), (2016, 12, 31, 23, 59, 59, 0));
    let coord = (next - last).total_nanoseconds();
    let elapsed = (next.to_tai_duration() - last.to_tai_duration()).total_nanoseconds();
    println!("UTC direct {coord} ns, TAI {elapsed} ns, second 60 returned as 59");
    assert_eq!((coord, elapsed), (NS, 2 * NS));
    for (civil, t) in [(before, last), (after, next)] {
        let tai = TaiFs(total(civil.convert(Scale::Tai, leaps).unwrap().label));
        assert_eq!(
            tai.split()
                .unwrap()
                .exact_epoch()
                .unwrap()
                .to_tai_duration(),
            t.to_tai_duration()
        );
    }
}

fn models(leaps: &Leaps) {
    for s in [-1, 0, MIDNIGHT] {
        let tai = epoch(Scale::Tai, s, 123_456_789_000_000);
        let tt = tai.convert(Scale::Tt, leaps).unwrap();
        assert_eq!(
            total(tt.label) - total(tai.label),
            32 * FS + 184_000_000_000_000
        );
        assert_eq!(tt.convert(Scale::Tai, leaps), Ok(tai));
        let tdb = tai.convert(Scale::Tdb, leaps).unwrap();
        let back = tdb.convert(Scale::Tai, leaps).unwrap();
        let inverse = total(back.label) - total(tai.label);
        let ext = TaiFs(total(tai.label))
            .split()
            .unwrap()
            .exact_epoch()
            .unwrap();
        assert_eq!(
            (ext.to_tt_duration() - ext.to_tai_duration()).total_nanoseconds(),
            32_184_000_000
        );
        let diff = ext.to_tdb_duration().total_nanoseconds() * 1_000_000 - total(tdb.label);
        println!("ground tdb {s} {} {}", tdb.label.sec, tdb.label.fs);
        println!("TAI {s} model difference {diff} fs, split inverse error {inverse} fs");
        assert!(inverse.abs() < 1_000);
        // Regression window for these three inputs only, not an accuracy bound.
        assert!((22_000_000_000..31_000_000_000).contains(&diff.abs()));
    }
}

fn main() {
    coordinates();
    let rows = publication();
    let leaps = Leaps::new(Records::new(&rows)).unwrap();
    civil(&leaps);
    models(&leaps);
    navigation::check();
}
