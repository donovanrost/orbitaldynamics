use super::{Error, Gps, Interval, Tai, Tt};

const F: i64 = 1_000_000_000_000_000;
const L: i64 = 1 << 52;

fn span(n: i128) -> Interval {
    Interval::from_femtoseconds(n).unwrap()
}

#[test]
fn bounds_and_invalid_inputs() {
    let one = span(1);
    assert_eq!(Tai::new(-L, 0), Ok(Tai::MIN));
    assert_eq!(Tai::new(L, F - 1), Ok(Tai::MAX));
    assert_eq!(Tai::MAX.since(Tai::MIN), Interval::MAX);
    assert_eq!(Tai::MIN.since(Tai::MAX), Interval::MIN);
    assert_eq!(Tai::MIN.checked_add(Interval::MAX), Ok(Tai::MAX));
    assert_eq!(Tai::MAX.checked_add(Interval::MIN), Ok(Tai::MIN));
    for s in [i64::MIN, -L - 1, L + 1, i64::MAX] {
        assert_eq!(Tai::new(s, F - 1), Err(Error::Range));
    }
    for f in [i64::MIN, -1, F, i64::MAX] {
        assert_eq!(Tai::new(0, f), Err(Error::Parts));
    }
    for s in [i64::MIN, -2 * L - 1, 2 * L + 1, i64::MAX] {
        assert_eq!(Interval::from_seconds(s), Err(Error::Range));
    }
    for n in [i128::MIN, i128::MAX] {
        assert_eq!(Tai::from_femtoseconds(n), Err(Error::Range));
        assert_eq!(Interval::from_femtoseconds(n), Err(Error::Range));
    }
    for (label, bound, step) in [
        (Tai::MIN, Interval::MIN, -one),
        (Tai::MAX, Interval::MAX, one),
    ] {
        let t = label.femtoseconds();
        let d = bound.femtoseconds();
        assert_eq!(Tai::from_femtoseconds(t), Ok(label));
        assert_eq!(span(d), bound);
        assert_eq!(
            Tai::from_femtoseconds(t + step.femtoseconds()),
            Err(Error::Range)
        );
        assert_eq!(
            Interval::from_femtoseconds(d + step.femtoseconds()),
            Err(Error::Range)
        );
        assert_eq!(label.checked_add(step), Err(Error::Range));
        assert_eq!(bound.checked_add(step), Err(Error::Range));
        assert_eq!(bound.checked_sub(-step), Err(Error::Range));
    }
}

#[test]
fn split_borrow_and_carry() {
    let labels = [-L, -L + 1, -2, -1, 0, 1, 536_500_800, L - 1, L];
    for s in labels {
        for f in [0, 1, F / 2, F - 1] {
            let start = Tai::new(s, f).unwrap();
            assert_eq!(start.parts(), (s, f));
            for t in labels {
                for g in [0, 1, F / 2, F - 1] {
                    let stop = Tai::new(t, g).unwrap();
                    let dt = stop.since(start);
                    let expected = if g < f {
                        (t - s - 1, g + F - f)
                    } else {
                        (t - s, g - f)
                    };
                    assert_eq!(dt.parts(), expected);
                    assert_eq!(start.checked_add(dt), Ok(stop));
                    assert_eq!(stop.checked_add(-dt), Ok(start));
                    assert_eq!(start.cmp(&stop), (s, f).cmp(&(t, g)));
                }
            }
        }
    }
    assert_eq!(Tai::from_femtoseconds(-1).unwrap().parts(), (-1, F - 1));
    assert_eq!(span(-1).parts(), (-1, F - 1));
    let a = Tai::new(536_500_800, 0).unwrap();
    let b = a.checked_add(span(1)).unwrap();
    assert!(b > a);
    assert_eq!(b.since(a), span(1));
    assert_eq!(a.femtoseconds() as f64, b.femtoseconds() as f64);
}

#[test]
fn solver_boundary() {
    assert_eq!(Interval::ZERO.seconds().unwrap().to_bits(), 0);
    for sign in [-1, 1] {
        let s = sign as f64;
        assert_eq!(span(sign).seconds(), Ok(s * 1e-15));
        assert_eq!(span(sign * 600 * F as i128).seconds(), Ok(s * 600.0));
        assert_eq!(
            span(sign * (600 * F as i128 + 1)).seconds(),
            Err(Error::Precision)
        );
        assert_eq!(
            span(sign * 8_900_000_000_000_007).seconds(),
            Ok(s * 8.900000000000007)
        );
        assert_eq!(
            span(sign * 8_900_000_000_000_008).seconds(),
            Err(Error::Precision)
        );
        assert_eq!(
            Interval::from_seconds(sign as i64 * 2 * L)
                .unwrap()
                .seconds(),
            Ok(s * (2 * L) as f64)
        );
        assert_eq!(
            span(sign * Interval::MAX.femtoseconds()).seconds(),
            Err(Error::Precision)
        );
        // An odd multiple of 2^-16 s lies exactly halfway between two fs.
        let below = 16 * F as i128 + (F >> 16) as i128;
        assert_eq!(span(sign * below).seconds(), Err(Error::Precision));
        assert_eq!(
            span(sign * (below + 1)).seconds(),
            Ok(s * (16.0 + 1.0 / 65536.0))
        );
    }
}

// Compare five adjacent floats on a common integer grid. Casting n then
// dividing introduces at most two rounding steps. Decode the candidates
// independently of the production scaling and rounding algorithm.
fn oracle(n: i128) -> Result<f64, Error> {
    let x = n as f64 / F as f64;
    let xs = [
        x.next_down().next_down(),
        x.next_down(),
        x,
        x.next_up(),
        x.next_up().next_up(),
    ];
    let power = |v: f64| (v.to_bits() >> 52) as i32 - 1023 - 52;
    let shift = (-power(xs[0])).max(0);
    let grid = 1_i128 << shift;
    let exact = |v: f64| {
        let m = (v.to_bits() & ((1 << 52) - 1)) | (1 << 52);
        (m as i128 * F as i128) << (power(v) + shift)
    };
    let best = xs
        .into_iter()
        .min_by_key(|&v| ((exact(v) - n * grid).abs(), v.to_bits() & 1))
        .unwrap();
    if (exact(best) + grid / 2) / grid == n {
        Ok(best)
    } else {
        Err(Error::Precision)
    }
}

#[test]
fn nearest_binary64_and_exact_recovery() {
    let check = |n: i128| {
        if n > 0 && n <= Interval::MAX.femtoseconds() {
            let expected = oracle(n);
            assert_eq!(span(n).seconds(), expected, "{n} fs");
            assert_eq!(span(-n).seconds(), expected.map(|v| -v), "-{n} fs");
        }
    };
    for bit in 0..=53 {
        for offset in -64..=64 {
            check((1_i128 << bit) + offset);
            check(((F as i128) << bit) + offset);
            check(((F as i128) << bit) + (F as i128 >> 16) + offset);
        }
    }
    let mut seed = 17_u64;
    for _ in 0..4096 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        check(seed as i128);
        check((seed as i128) << 38);
        check(seed as i128 % (16 * F as i128));
    }

    // Above 8 s adjacent floats are more than 1 fs apart. Start from
    // arbitrary significands in every such binade to force successful
    // projections even where almost every integer input is rejected.
    for exponent in 3..=52 {
        let denominator = 1_i128 << (52 - exponent);
        for _ in 0..64 {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let m = (1_u64 << 52) | (seed >> 12);
            let x = m as f64 / denominator as f64;
            let n = (m as i128 * F as i128 + denominator / 2) / denominator;
            assert_eq!(span(n).seconds(), Ok(x));
            assert_eq!(span(-n).seconds(), Ok(-x));
            check(n - 1);
            check(n);
            check(n + 1);
        }
    }
}

#[test]
fn known_labels_and_week_origins() {
    // USNO J2000.0, GPS week zero and the first instant after the 2016 leap.
    let gps_origin = -630_763_200;
    assert_eq!(gps_origin + 1042 * 604_800 + 6 * 86_400 + 43_200, 0);
    for (tai, tt, gps) in [
        ((0, 0), (32, 184_000_000_000_000), (-19, 0)),
        (
            (-33, 816_000_000_000_000),
            (0, 0),
            (-52, 816_000_000_000_000),
        ),
        ((19, 0), (51, 184_000_000_000_000), (0, 0)),
        (
            (-630_763_181, 0),
            (-630_763_149, 184_000_000_000_000),
            (gps_origin, 0),
        ),
        (
            (536_500_837, 0),
            (536_500_869, 184_000_000_000_000),
            (gps_origin + 1930 * 604_800 + 18, 0),
        ),
    ] {
        let t = Tai::new(tai.0, tai.1).unwrap();
        let g = Gps::new(gps.0, gps.1).unwrap();
        let terrestrial = Tt::new(tt.0, tt.1).unwrap();
        assert_eq!(g.tai(), Ok(t));
        assert_eq!(terrestrial.tai(), Ok(t));
        assert_eq!(Gps::from_tai(t), Ok(g));
        assert_eq!(Tt::from_tai(t), Ok(terrestrial));
    }
}

#[test]
fn independent_target_limits() {
    let tick = span(1);
    // Last admissible input and first refusal in each direction.
    let upper = Tai::new(L - 32, 816_000_000_000_000 - 1).unwrap();
    let lower = Tai::new(-L + 19, 0).unwrap();
    assert_eq!(Tt::from_tai(upper), Ok(Tt::MAX));
    assert_eq!(Gps::from_tai(lower), Ok(Gps::MIN));
    assert_eq!(
        Tt::from_tai(upper.checked_add(tick).unwrap()),
        Err(Error::Range)
    );
    assert_eq!(
        Gps::from_tai(lower.checked_add(-tick).unwrap()),
        Err(Error::Range)
    );
    let tt = Tt::new(-L + 32, 184_000_000_000_000).unwrap();
    let gps = Gps::new(L - 19, F - 1).unwrap();
    assert_eq!(tt.tai(), Ok(Tai::MIN));
    assert_eq!(gps.tai(), Ok(Tai::MAX));
    assert_eq!(tt.checked_add(-tick).unwrap().tai(), Err(Error::Range));
    assert_eq!(gps.checked_add(tick).unwrap().tai(), Err(Error::Range));
    for step in [Interval::ZERO, tick] {
        assert_eq!(Tt::MIN.checked_add(step).unwrap().tai(), Err(Error::Range));
        assert_eq!(
            Gps::MAX.checked_add(-step).unwrap().tai(),
            Err(Error::Range)
        );
        assert_eq!(
            Tt::from_tai(Tai::MAX.checked_add(-step).unwrap()),
            Err(Error::Range)
        );
        assert_eq!(
            Gps::from_tai(Tai::MIN.checked_add(step).unwrap()),
            Err(Error::Range)
        );
        for t in [
            lower.checked_add(step).unwrap(),
            upper.checked_add(-step).unwrap(),
        ] {
            let g = Gps::from_tai(t).unwrap();
            let tt = Tt::from_tai(t).unwrap();
            assert_eq!(Tt::from_tai(g.tai().unwrap()), Ok(tt));
            assert_eq!(Gps::from_tai(tt.tai().unwrap()), Ok(g));
        }
    }
    assert_eq!(Tt::MAX.checked_add(tick), Err(Error::Range));
    assert_eq!(Tt::MIN.checked_add(-tick), Err(Error::Range));
    assert_eq!(Gps::MAX.checked_add(tick), Err(Error::Range));
    assert_eq!(Gps::MIN.checked_add(-tick), Err(Error::Range));
    assert_eq!(Gps::new(0, -1), Err(Error::Parts));
    assert_eq!(Tt::new(0, F), Err(Error::Parts));
}

#[test]
fn navigation_grid_never_rounds() {
    for ns in [i64::MIN, -630_763_200_000_000_001, -1, 0, 1, i64::MAX] {
        let g = Gps::from_nanoseconds(ns);
        assert_eq!(
            g.parts(),
            (
                ns.div_euclid(1_000_000_000),
                ns.rem_euclid(1_000_000_000) * 1_000_000
            )
        );
        assert_eq!(
            Gps::from_tai(g.tai().unwrap()).unwrap().nanoseconds(),
            Ok(ns)
        );
        for delta in [-999_999, -1, 1, 999_999] {
            assert_eq!(
                g.checked_add(span(delta)).unwrap().nanoseconds(),
                Err(Error::Precision)
            );
        }
    }
    for (ns, step) in [(i64::MIN, -1), (i64::MAX, 1)] {
        let outside = Gps::from_nanoseconds(ns)
            .checked_add(span(step * 1_000_000))
            .unwrap();
        assert_eq!(outside.nanoseconds(), Err(Error::Range));
        assert_eq!(
            outside.checked_add(span(step)).unwrap().nanoseconds(),
            Err(Error::Precision)
        );
    }
}

#[test]
fn exact_offsets_and_signed_differences() {
    let mut seed = 17_u64;
    let mut previous = Tai::new(0, 0).unwrap();
    for second in [-33, -1, 0, 19, 536_500_800]
        .into_iter()
        .chain((0..1000).map(|_| {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (seed as i64) % (L - 33)
        }))
    {
        for fraction in [0, 1, 816_000_000_000_000 - 1, 816_000_000_000_000, F - 1] {
            let t = Tai::new(second, fraction).unwrap();
            let tt = Tt::from_tai(t).unwrap();
            let g = Gps::from_tai(t).unwrap();
            let sum = fraction + 184_000_000_000_000;
            assert_eq!(tt.parts(), (second + 32 + sum / F, sum % F));
            assert_eq!(g.parts(), (second - 19, fraction));
            assert_eq!(tt.tai(), Ok(t));
            assert_eq!(g.tai(), Ok(t));
            let dt = t.since(previous);
            let old_tt = Tt::from_tai(previous).unwrap();
            let old_g = Gps::from_tai(previous).unwrap();
            assert_eq!(tt.since(old_tt), dt);
            assert_eq!(g.since(old_g), dt);
            assert_eq!(tt.cmp(&old_tt), t.cmp(&previous));
            assert_eq!(g.cmp(&old_g), t.cmp(&previous));
            previous = t;
        }
    }
}
