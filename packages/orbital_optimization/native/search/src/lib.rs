use orbital_optimization_search::{
    grid::Grid,
    neighborhood::{self, Axis, Direction, Number, Outcome, MAX_AXES},
};
use rustler::{Binary, Encoder, Env, Error, NifResult, Term};

rustler::atoms! { scalar, overflow, decrease, increase, offered, below_minimum_bound, above_maximum_bound, alternative_limit }

fn number(term: Term) -> NifResult<Option<Number>> {
    if term.is_float() {
        Ok(Some(Number::Float(term.decode()?)))
    } else if term.is_number() {
        Ok(term.decode::<i64>().ok().map(Number::Integer))
    } else {
        Err(Error::BadArg)
    }
}

fn encode<I: Encoder>(env: Env, number: Number<I>) -> Term {
    match number {
        Number::Integer(i) => i.encode(env),
        Number::Float(f) => f.encode(env),
    }
}

#[rustler::nif]
fn neighborhood(rows: Term, limit: usize) -> NifResult<Term> {
    let env = rows.get_env();
    let mut rows = rows;
    let mut axes = Vec::with_capacity(MAX_AXES);
    let mut bytes = 0;
    while !rows.is_empty_list() {
        if axes.len() == MAX_AXES {
            return Err(Error::BadArg);
        }
        let (row, tail) = rows.list_get_cell()?;
        rows = tail;
        let (name, value, step, bounds): (Binary, Term, Term, Option<(Term, Term)>) =
            row.decode()?;
        bytes += name.len();
        if bytes > 8192 {
            return Ok(scalar().encode(env));
        }
        let (Some(value), Some(step)) = (number(value)?, number(step)?) else {
            return Ok(scalar().encode(env));
        };
        let bounds = if let Some((lo, hi)) = bounds {
            let (Some(lo), Some(hi)) = (number(lo)?, number(hi)?) else {
                return Ok(scalar().encode(env));
            };
            Some((lo, hi))
        } else {
            None
        };
        axes.push(Axis {
            name: name.as_slice(),
            value,
            step,
            bounds,
        });
    }
    let poll = match neighborhood::generate(&mut axes, limit) {
        Ok(poll) => poll,
        Err(neighborhood::Error::Overflow) => return Ok(overflow().encode(env)),
        // Ground validation rules out the remaining input errors.
        Err(_) => return Err(Error::BadArg),
    };
    let names = poll
        .seed
        .iter()
        .map(|a| std::str::from_utf8(a.name).map_err(|_| Error::BadArg))
        .collect::<NifResult<Vec<_>>>()?;
    let moves = poll
        .attempts
        .iter()
        .map(|a| {
            let direction = match a.direction {
                Direction::Decrease => decrease(),
                Direction::Increase => increase(),
            };
            let outcome = match a.outcome {
                Outcome::Offered => offered(),
                Outcome::BelowMinimum => below_minimum_bound(),
                Outcome::AboveMaximum => above_maximum_bound(),
                Outcome::AlternativeLimit => alternative_limit(),
            };
            (
                a.generation,
                a.axis,
                direction,
                encode(env, a.delta),
                encode(env, a.to),
                outcome,
            )
        })
        .collect::<Vec<_>>();
    Ok((names, moves, poll.alternatives, poll.truncated).encode(env))
}

#[rustler::nif]
fn grid(epochs: usize, deltas: usize, consumed: usize) -> NifResult<Vec<(usize, usize, usize)>> {
    let grid = Grid::new(epochs, deltas).map_err(|_| Error::BadArg)?;
    let page = grid.page(consumed, 512).map_err(|_| Error::BadArg)?;
    Ok(page
        .map(|cell| (cell.ordinal, cell.epoch, cell.delta))
        .collect())
}

rustler::init!("Elixir.Orbital.Optimization.Search.Native");
