//! Deterministic scoring and ranking of already evaluated alternatives.
//! Names and IDs compare as bytes. Indices always refer to the input slice.
//! No proposal generation, feasibility policy or callback runtime is required.
#![forbid(unsafe_code)]

use std::cmp::Ordering;

/// A single named contribution, before summation.
#[derive(Clone, Copy, Debug)]
pub enum Value {
    Integer(i64),
    Float(f64),
}

/// Integer sums remain exact until the first floating-point addition.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Score {
    Integer(i128),
    Float(f64),
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    EmptyTerms,
    DuplicateName,
    NonFinite,
    Overflow,
    InvalidSeed,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::EmptyTerms => f.write_str("empty ranking terms"),
            Self::DuplicateName => f.write_str("duplicate term name"),
            Self::NonFinite => f.write_str("non-finite ranking value"),
            Self::Overflow => f.write_str("ranking arithmetic overflow"),
            Self::InvalidSeed => f.write_str("invalid ranking seed"),
        }
    }
}

impl core::error::Error for Error {}

/// Conversion used when integer arithmetic meets binary64.
/// Nearest rounds once. Limbs64 reproduces high-to-low unsigned word
/// accumulation for ground runtimes that round each word separately.
#[derive(Clone, Copy, Debug)]
pub enum Conversion {
    Nearest,
    Limbs64,
}

impl Score {
    fn finite(self) -> Result<Self, Error> {
        match self {
            Self::Float(f) if !f.is_finite() => Err(Error::NonFinite),
            _ => Ok(self),
        }
    }

    fn float(self, conversion: Conversion) -> f64 {
        match self {
            Self::Integer(i) => match conversion {
                Conversion::Nearest => i as f64,
                Conversion::Limbs64 => integer_float(i),
            },
            Self::Float(f) => f,
        }
    }

    fn difference(self, other: Self, conversion: Conversion) -> Result<Self, Error> {
        match (self, other) {
            (Self::Integer(a), Self::Integer(b)) => {
                a.checked_sub(b).map(Self::Integer).ok_or(Error::Overflow)
            }
            _ => Self::Float(self.float(conversion) - other.float(conversion))
                .finite()
                .map_err(|_| Error::Overflow),
        }
    }

    fn compare(&self, other: &Self) -> Ordering {
        match (*self, *other) {
            (Self::Integer(a), Self::Integer(b)) => a.cmp(&b),
            (Self::Integer(i), Self::Float(f)) => mixed(i, f),
            (Self::Float(f), Self::Integer(i)) => mixed(i, f).reverse(),
            (Self::Float(a), Self::Float(b)) => a.partial_cmp(&b).expect("finite scores"),
        }
    }
}

fn mixed(i: i128, f: f64) -> Ordering {
    // Above 2^53 compare the integral float exactly. Guard the saturating
    // cast at +2^127, where converting i128::MAX would round up.
    if f >= -(i128::MIN as f64) {
        Ordering::Less
    } else if f < i128::MIN as f64 {
        Ordering::Greater
    } else {
        i.cmp(&(f as i128))
            .then_with(|| 0.0_f64.partial_cmp(&f.fract()).expect("finite score"))
    }
}

/// Sort one row in place, then left-fold from integer zero. Call once per
/// row of a batch, reusing the same scratch slice across rows if desired.
pub fn score(terms: &mut [(&[u8], Value)]) -> Result<Score, Error> {
    score_with(terms, Conversion::Nearest)
}

/// Score using an explicit integer conversion profile.
pub fn score_with(terms: &mut [(&[u8], Value)], conversion: Conversion) -> Result<Score, Error> {
    if terms.is_empty() {
        return Err(Error::EmptyTerms);
    }
    terms.sort_unstable_by_key(|t| t.0);
    let mut sum = Score::Integer(0);
    let mut previous = None;
    for &(name, value) in terms.iter() {
        if previous == Some(name) {
            return Err(Error::DuplicateName);
        }
        previous = Some(name);
        let term = match value {
            Value::Integer(i) => Score::Integer(i.into()),
            Value::Float(f) => Score::Float(f).finite()?,
        };
        sum = match (sum, term) {
            (Score::Integer(a), Score::Integer(b)) => {
                Score::Integer(a.checked_add(b).ok_or(Error::Overflow)?)
            }
            _ => Score::Float(sum.float(conversion) + term.float(conversion))
                .finite()
                .map_err(|_| Error::Overflow)?,
        };
    }
    Ok(sum)
}

#[derive(Clone, Copy, Debug)]
pub enum Direction {
    Minimize,
    Maximize,
}

/// IDs are tie keys. Even identical rows retain their input positions.
#[derive(Clone, Copy, Debug)]
pub struct Candidate<'a, K = Score> {
    pub id: &'a [u8],
    pub generation: usize,
    pub score: K,
    pub eligible: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Relation {
    Selected,
    EqualToSelected,
    Worse,
    Ineligible,
}

#[derive(Debug, PartialEq)]
pub struct Ranking {
    /// One-based rank is position plus one for the first eligible_count entries.
    pub order: Vec<(usize, Relation)>,
    pub eligible_count: usize,
    pub selected: Option<usize>,
}

/// Rank opaque keys using a total numeric comparator in ascending order.
/// Rejected rows follow all eligible rows, ignoring their scores.
pub fn rank_by<K>(
    rows: &[Candidate<'_, K>],
    direction: Direction,
    compare: impl Fn(&K, &K) -> Ordering,
) -> Ranking {
    let mut indices: Vec<_> = (0..rows.len()).collect();
    indices.sort_by(|&i, &j| {
        let (a, b) = (&rows[i], &rows[j]);
        b.eligible
            .cmp(&a.eligible)
            .then_with(|| {
                if !a.eligible {
                    Ordering::Equal
                } else {
                    match direction {
                        Direction::Maximize => compare(&b.score, &a.score),
                        Direction::Minimize => compare(&a.score, &b.score),
                    }
                }
            })
            .then_with(|| a.generation.cmp(&b.generation))
            .then_with(|| a.id.cmp(b.id))
    });
    let eligible_count = indices.partition_point(|&i| rows[i].eligible);
    let selected = indices.first().copied().filter(|&i| rows[i].eligible);
    let order = indices
        .into_iter()
        .map(|i| {
            let relation = match selected {
                Some(best) if i == best => Relation::Selected,
                Some(best) if rows[i].eligible => {
                    if compare(&rows[i].score, &rows[best].score).is_eq() {
                        Relation::EqualToSelected
                    } else {
                        Relation::Worse
                    }
                }
                _ => Relation::Ineligible,
            };
            (i, relation)
        })
        .collect();
    Ranking {
        order,
        eligible_count,
        selected,
    }
}

#[derive(Debug, PartialEq)]
pub struct ResultSet {
    pub ranking: Ranking,
    /// Candidate minus seed, in input order, including rejected candidates.
    pub deltas: Vec<Score>,
    /// Direction-adjusted gain when both seed and winner are eligible.
    pub improvement: Option<Score>,
}

/// Rank a supplied batch and compare every score with the designated seed.
pub fn rank(rows: &[Candidate<'_>], direction: Direction, seed: usize) -> Result<ResultSet, Error> {
    rank_with(rows, direction, seed, Conversion::Nearest)
}

/// Rank with the same conversion profile used for scoring. Comparisons
/// remain exact regardless of the profile used for subtraction.
pub fn rank_with(
    rows: &[Candidate<'_>],
    direction: Direction,
    seed: usize,
    conversion: Conversion,
) -> Result<ResultSet, Error> {
    let seed = rows.get(seed).ok_or(Error::InvalidSeed)?;
    for row in rows {
        row.score.finite()?;
    }
    let ranking = rank_by(rows, direction, Score::compare);
    let improvement = ranking
        .selected
        .filter(|_| seed.eligible)
        .map(|i| match direction {
            Direction::Maximize => rows[i].score.difference(seed.score, conversion),
            Direction::Minimize => seed.score.difference(rows[i].score, conversion),
        })
        .transpose()?;
    let deltas = rows
        .iter()
        .map(|r| r.score.difference(seed.score, conversion))
        .collect::<Result<_, _>>()?;
    Ok(ResultSet {
        ranking,
        deltas,
        improvement,
    })
}

// Match 64-bit OTP big_to_double: each unsigned limb rounds before
// addition. A single i128 cast differs, for example at 2^65 - 2049.
fn integer_float(i: i128) -> f64 {
    if let Ok(small) = i64::try_from(i) {
        return small as f64;
    }
    let magnitude = i.unsigned_abs();
    let f = (magnitude >> 64) as f64 * 18_446_744_073_709_551_616.0 + (magnitude as u64) as f64;
    if i < 0 {
        -f
    } else {
        f
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use Direction::*;
    use Score::{Float as F, Integer as I};

    #[test]
    fn ordered_fold() {
        use Value::{Float, Integer as Int};
        assert_eq!(
            score(&mut [(b"z", Float(-1e16)), (b"a", Int(1)), (b"B", Float(1e16))]),
            Ok(F(0.0))
        );
        assert_eq!(
            score(&mut [(b"a", Int(i64::MAX)), (b"b", Int(i64::MAX))]),
            Ok(I(2 * i64::MAX as i128))
        );
        assert_eq!(
            score(&mut [
                (b"a", Int(1 << 53)),
                (b"b", Int(1)),
                (b"c", Int(1)),
                (b"d", Float(0.0))
            ]),
            Ok(F(9007199254740994.0))
        );
        assert_eq!(
            score(&mut [(b"a", Float(-0.0))])
                .unwrap()
                .float(Conversion::Nearest)
                .to_bits(),
            0
        );
        assert_eq!(integer_float((1 << 65) - 2049), (1_u128 << 65) as f64);
        assert_eq!(
            integer_float(-((1 << 116) + (1 << 63) + 1)),
            -((1_u128 << 116) as f64)
        );
        assert_eq!(score(&mut []), Err(Error::EmptyTerms));
        assert_eq!(
            score(&mut [(b"x".as_slice(), Int(1)); 2]),
            Err(Error::DuplicateName)
        );
        assert_eq!(
            score(&mut [(b"x", Float(f64::INFINITY))]),
            Err(Error::NonFinite)
        );
        assert_eq!(
            score(&mut [(b"x", Float(f64::MAX)), (b"y", Float(f64::MAX))]),
            Err(Error::Overflow)
        );
    }

    #[test]
    fn mixed_order() {
        use Ordering::*;
        for (i, f, order) in [
            (0, -0.0, Equal),
            (1, 1.0, Equal),
            (0, -0.5, Greater),
            (-1, -0.5, Less),
            ((1 << 53) + 1, 9007199254740992.0, Greater),
            (i128::MAX, -(i128::MIN as f64), Less),
            (i128::MIN, i128::MIN as f64, Equal),
            (i128::MIN, -f64::MAX, Greater),
        ] {
            assert_eq!(I(i).compare(&F(f)), order);
            assert_eq!(F(f).compare(&I(i)), order.reverse());
        }
    }

    #[test]
    fn positional_selection_and_failures() {
        use Relation::*;
        let a = Candidate {
            id: b"z",
            generation: 1,
            score: I(1),
            eligible: true,
        };
        let mut rows = [
            a,
            a,
            Candidate {
                id: b"a",
                score: F(1.0),
                ..a
            },
            Candidate {
                generation: 0,
                eligible: false,
                score: I(99),
                ..a
            },
        ];
        let result = rank(&rows, Maximize, 3).unwrap();
        assert_eq!(
            result.ranking.order,
            [
                (2, Selected),
                (0, EqualToSelected),
                (1, EqualToSelected),
                (3, Ineligible)
            ]
        );
        assert_eq!(result.improvement, None);
        rows[0].score = I(-2);
        assert_eq!(rank(&rows, Minimize, 1).unwrap().improvement, Some(I(3)));
        rows.iter_mut().for_each(|r| r.eligible = false);
        let result = rank(&rows, Maximize, 0).unwrap();
        assert_eq!(result.ranking.selected, None);
        assert_eq!(result.ranking.order[0], (3, Ineligible));
        assert_eq!(rank(&rows, Maximize, 4), Err(Error::InvalidSeed));
        for (x, y, error) in [
            (I(i128::MIN), I(1), Error::Overflow),
            (F(f64::MAX), F(-f64::MAX), Error::Overflow),
            (F(f64::NAN), I(1), Error::NonFinite),
        ] {
            rows[0].score = x;
            rows[1].score = y;
            assert_eq!(rank(&rows, Maximize, 0), Err(error));
        }
    }

    #[test]
    fn conversion_changes_the_winner_only_at_the_rounding_boundary() {
        use Conversion::*;
        assert_eq!(integer_float(i128::MIN).to_bits(), 0xc7e0000000000000);
        for (profile, bits, winner) in [
            (Nearest, 0x43ffffffffffffff, 1),
            (Limbs64, 0x4400000000000000, 0),
        ] {
            let max = i64::MAX;
            let seed = score_with(
                &mut [
                    (b"a", Value::Integer(max)),
                    (b"b", Value::Integer(max)),
                    (b"c", Value::Integer(max)),
                    (b"d", Value::Integer(max - 2045)),
                    (b"e", Value::Float(0.0)),
                ],
                profile,
            )
            .unwrap();
            assert_eq!(seed.float(profile).to_bits(), bits);
            let a = Candidate {
                id: b"seed",
                generation: 0,
                score: seed,
                eligible: true,
            };
            let b = Candidate {
                id: b"move",
                generation: 1,
                score: F(36893488147419103232.0),
                eligible: true,
            };
            assert_eq!(
                rank_with(&[a, b], Maximize, 0, profile)
                    .unwrap()
                    .ranking
                    .selected,
                Some(winner)
            );
            assert_eq!(I((1 << 65) - 2049).difference(F(0.0), profile), Ok(seed));
        }
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
