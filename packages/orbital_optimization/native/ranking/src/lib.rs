use orbital_optimization_ranking::{
    rank_by, rank_with, score_with, Candidate, Conversion, Direction, Relation, Score, Value,
};
use rustler::{types::map::MapIterator, Atom, Binary, Encoder, Env, Error, NifResult, Term};

rustler::atoms! { dirty, overflow, selected, equal, worse, ineligible }

// Bound the actual input as it is decoded, before allocating or sorting.
// Retry large batches on the dirty scheduler with the original terms.
const ROWS: usize = 65;
const TERMS: usize = 256;
const BYTES: usize = 8192;

fn profile(limbs: bool) -> Conversion {
    if limbs {
        Conversion::Limbs64
    } else {
        Conversion::Nearest
    }
}

fn encode(env: Env, score: Score) -> Term {
    match score {
        Score::Integer(i) => i.encode(env),
        Score::Float(f) => f.encode(env),
    }
}

#[rustler::nif]
fn score_small(input: Term, limbs: bool) -> NifResult<Term> {
    scores(input, true, limbs)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn score_batch(input: Term, limbs: bool) -> NifResult<Term> {
    scores(input, false, limbs)
}

fn scores(mut input: Term, small: bool, limbs: bool) -> NifResult<Term> {
    let env = input.get_env();
    let mut terms = Vec::new();
    let mut output = Vec::new();
    let mut count = 0;
    let mut bytes = 0;
    while !input.is_empty_list() {
        let (row, tail) = input.list_get_cell()?;
        input = tail;
        if small && output.len() >= ROWS {
            return Ok(dirty().encode(env));
        }
        // An already reduced exceptional row passes through untouched.
        if row.is_number() {
            output.push(row);
            continue;
        }
        count += row.map_size()?;
        if small && count > TERMS {
            return Ok(dirty().encode(env));
        }
        terms.clear();
        for (key, value) in MapIterator::new(row).ok_or(Error::BadArg)? {
            let name = key.decode::<Binary>()?.as_slice();
            bytes += name.len();
            if small && bytes > BYTES {
                return Ok(dirty().encode(env));
            }
            let v = if value.is_float() {
                Value::Float(value.decode()?)
            } else {
                Value::Integer(value.decode()?)
            };
            terms.push((name, v));
        }
        output.push(encode(
            env,
            score_with(&mut terms, profile(limbs)).map_err(|_| Error::BadArg)?,
        ));
    }
    Ok(output.encode(env))
}

#[rustler::nif]
fn rank_small(input: Term, maximize: bool, limbs: bool, seed: usize) -> NifResult<Term> {
    ranking(input, maximize, true, limbs, seed)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn rank_batch(input: Term, maximize: bool, limbs: bool, seed: usize) -> NifResult<Term> {
    ranking(input, maximize, false, limbs, seed)
}

fn relation(r: Relation) -> Atom {
    match r {
        Relation::Selected => selected(),
        Relation::EqualToSelected => equal(),
        Relation::Worse => worse(),
        Relation::Ineligible => ineligible(),
    }
}

fn ranking(
    mut input: Term,
    maximize: bool,
    small: bool,
    limbs: bool,
    seed: usize,
) -> NifResult<Term> {
    let env = input.get_env();
    let direction = if maximize {
        Direction::Maximize
    } else {
        Direction::Minimize
    };
    let mut rows = Vec::new();
    let mut bytes = 0;
    let mut wide = false;
    while !input.is_empty_list() {
        let (row, tail) = input.list_get_cell()?;
        input = tail;
        if small && rows.len() >= ROWS {
            return Ok(dirty().encode(env));
        }
        let (id, generation, key, eligible): (Binary, usize, Term, bool) = row.decode()?;
        bytes += id.len();
        if small && bytes > BYTES {
            return Ok(dirty().encode(env));
        }
        if !key.is_number() {
            return Err(Error::BadArg);
        }
        if key.is_integer() && key.decode::<i64>().is_err() {
            if small {
                return Ok(dirty().encode(env));
            }
            // Leave one sign bit of headroom for arbitrary pair differences.
            let limit = 1_i128 << 126;
            wide |= key < (-limit).encode(env) || key >= limit.encode(env);
        }
        rows.push(Candidate {
            id: id.as_slice(),
            generation,
            score: key,
            eligible,
        });
    }
    if seed >= rows.len() {
        return Err(Error::BadArg);
    }
    if wide {
        let result = rank_by(&rows, direction, Term::cmp);
        let order: Vec<_> = result
            .order
            .into_iter()
            .map(|(i, r)| (i, relation(r)))
            .collect();
        return Ok((result.eligible_count, order).encode(env));
    }
    let numeric = rows
        .iter()
        .map(|row| {
            let key = row.score;
            let score = if key.is_float() {
                Score::Float(key.decode()?)
            } else {
                Score::Integer(key.decode()?)
            };
            Ok(Candidate {
                id: row.id,
                generation: row.generation,
                score,
                eligible: row.eligible,
            })
        })
        .collect::<NifResult<Vec<_>>>()?;
    let Ok(result) = rank_with(&numeric, direction, seed, profile(limbs)) else {
        return Ok(overflow().encode(env));
    };
    let order: Vec<_> = result
        .ranking
        .order
        .into_iter()
        .map(|(i, r)| (i, relation(r), encode(env, result.deltas[i])))
        .collect();
    Ok((
        result.ranking.eligible_count,
        order,
        result.improvement.map(|s| encode(env, s)),
    )
        .encode(env))
}

rustler::init!("Elixir.Orbital.Optimization.LocalSearch.Native");
