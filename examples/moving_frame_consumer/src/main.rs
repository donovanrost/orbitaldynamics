//! Synthetic station at TT noon on 2000-01-01, with UT1 = UTC = TAI − 32 s.
//! This checks kinematics only. No measured Earth orientation is implied.
use ardatz::*;
use denbora::{Interval, Tai};
use neurri::{AngularVelocity, Position, Velocity};
use orbital_foundation_rotation::{Quaternion, UnitQuaternion};
use std::alloc::{GlobalAlloc, Layout, System};
use std::f64::consts::TAU;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

struct Count;
static ALLOCATIONS: AtomicUsize = AtomicUsize::new(0);
#[global_allocator]
static ALLOCATOR: Count = Count;

// SAFETY: Forward each request and its unchanged layout to the system allocator.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

type Site = Frame<Station, Itrf>;
type Space = Frame<EarthCentre, Gcrf>;
const SITE: Site = Frame(Station(7), Itrf);
const RATE: f64 = TAU * 1.002_737_811_911_354_6 / 86400.;
const DRIFT: f64 = 0.001;

fn state(p: [f64; 3], v: [f64; 3]) -> State {
    State {
        position: Position::from_km(p).unwrap(),
        velocity: Velocity::from_km_per_s(v).unwrap(),
    }
}

fn path(stamp: Stamp, t: f64, rate: f64, drift: f64) -> Transform<Site, Space> {
    let fixed = Frame(EarthCentre, Itrf);
    let local = Transform::new(
        SITE,
        fixed,
        stamp,
        Motion {
            attitude: UnitQuaternion::checked(Quaternion([1., 0., 0., 0.])).unwrap(),
            target_rate: AngularVelocity::from_rad_per_s([0.; 3]).unwrap(),
            origin: state([6378., DRIFT * t, 0.], [0., drift, 0.]),
        },
    );
    let angle = TAU * 0.7790572732640 + RATE * (t - 64.184);
    let (s, c) = (angle / 2.).sin_cos();
    let earth = Transform::new(
        fixed,
        Frame(EarthCentre, Gcrf),
        stamp,
        Motion {
            attitude: UnitQuaternion::checked(Quaternion([c, 0., 0., s])).unwrap(),
            target_rate: AngularVelocity::from_rad_per_s([0., 0., rate]).unwrap(),
            origin: state([0.; 3], [0.; 3]),
        },
    );
    local.then(earth).unwrap()
}

// Independent position only, using the ERFA era00 split into days and
// fractional turns. The station and local point both move in fixed axes.
fn reference(t: f64) -> [f64; 3] {
    let days = (t - 64.184) / 86400.;
    let (s, c) = (TAU * (days.fract() + 0.7790572732640 + 0.00273781191135448 * days)).sin_cos();
    let x = 6378.125 + 0.002 * t;
    let y = -0.25 + 0.004 * t;
    [c * x - s * y, s * x + c * y, 0.5 - 0.001 * t]
}

fn residual(a: [f64; 3], b: [f64; 3]) -> f64 {
    a.into_iter()
        .zip(b)
        .map(|(x, y)| (x - y).abs())
        .fold(0., f64::max)
}

fn main() {
    let start = ALLOCATIONS.load(Relaxed);
    let noon = Tai::new(-33, 816_000_000_000_000).unwrap();
    let stamp = Stamp {
        epoch: noon,
        context: Context(17),
    };
    let local = At {
        frame: SITE,
        stamp,
        value: state([0.125, -0.25, 0.5], [0.002, 0.003, -0.001]),
    };
    let edge = path(stamp, 0., -RATE, DRIFT);
    let sample: At<Frame<EarthCentre, Gcrf>, State> = edge.state(local).unwrap();
    assert_eq!(sample.stamp, stamp);
    assert_eq!(sample.frame, Frame(EarthCentre, Gcrf));
    assert_eq!(
        edge.state(At {
            frame: Frame(Station(8), Itrf),
            ..local
        }),
        Err(Error::Origin)
    );

    let mut position_error = residual(sample.value.position.km(), reference(0.));
    let mut slope = |fs: i128| {
        let mut adjacent = |delta| {
            let epoch = noon
                .checked_add(Interval::from_femtoseconds(delta).unwrap())
                .unwrap();
            let t = epoch.since(noon).seconds().unwrap();
            let date = Stamp { epoch, ..stamp };
            let p =
                Position::from_km([0.125 + 0.002 * t, -0.25 + 0.003 * t, 0.5 - 0.001 * t]).unwrap();
            let out = path(date, t, -RATE, DRIFT)
                .point(At {
                    frame: SITE,
                    stamp: date,
                    value: p,
                })
                .unwrap();
            let expected = reference(t);
            position_error = position_error.max(residual(out.value.km(), expected));
            expected
        };
        let plus = adjacent(fs);
        let minus = adjacent(-fs);
        let width = Interval::from_femtoseconds(2 * fs)
            .unwrap()
            .seconds()
            .unwrap();
        std::array::from_fn::<_, 3, _>(|i| (plus[i] - minus[i]) / width)
    };
    let full = slope(1_000_000_000_000_000);
    let half = slope(500_000_000_000_000);
    let velocity = std::array::from_fn(|i| (4. * half[i] - full[i]) / 3.);
    let velocity_error = residual(sample.value.velocity.km_per_s(), velocity);
    assert!(position_error < 1e-9 && velocity_error < 1e-10);
    let faults = [(0., DRIFT), (RATE, DRIFT), (-RATE, 0.)].map(|(rate, drift)| {
        let wrong = path(stamp, 0., rate, drift).state(local).unwrap();
        residual(wrong.value.velocity.km_per_s(), velocity)
    });
    assert!(faults.iter().all(|&e| e > 1e-4));
    let allocations = ALLOCATIONS.load(Relaxed) - start;
    assert_eq!(allocations, 0);
    println!(
        "Station errors {position_error:e} km, {velocity_error:e} km/s, faulty rates or drift {faults:?} km/s, {allocations} allocations"
    );
}
