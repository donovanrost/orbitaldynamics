use orbital_mission_analysis_scheduling::{
    self as scheduling, Balances, Budget, Conversion, Debit, Method, Number, Policy, Site, Window,
};
use rustler::{Atom, Decoder, Encoder, Env, Error, NifResult, Term};
use std::collections::HashMap;

rustler::atoms! {joint,exact,row_limit,site_limit,label_limit}
#[derive(Clone, Copy)]
struct Numeric(Number);
impl<'a> Decoder<'a> for Numeric {
    fn decode(t: Term<'a>) -> NifResult<Self> {
        Ok(Self(if t.is_float() {
            Number::Float(t.decode()?)
        } else {
            Number::Integer(t.decode::<i64>()?.into())
        }))
    }
}
impl Encoder for Numeric {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        match self.0 {
            Number::Integer(i) => i.encode(env),
            Number::Float(x) => x.encode(env),
        }
    }
}
type Costs = HashMap<String, Numeric>;
type Funds = HashMap<String, Costs>;
type Row = (
    String,
    String,
    usize,
    Numeric,
    Numeric,
    Option<Numeric>,
    Costs,
);
type Specs = Vec<(Numeric, Numeric)>;
type Output = (Atom, Vec<(usize, Numeric)>, usize, Vec<Numeric>, Numeric);

fn budget(costs: Costs) -> Budget {
    costs
        .into_iter()
        .map(|(key, Numeric(n))| {
            (
                key,
                match n {
                    Number::Integer(i) => i as f64,
                    Number::Float(x) => x,
                },
            )
        })
        .collect()
}
fn funds(bs: Funds) -> Balances {
    bs.into_iter()
        .map(|(asset, costs)| (asset, budget(costs)))
        .collect()
}
fn windows(input: Vec<Row>) -> Vec<Window> {
    input
        .into_iter()
        .map(|(id, asset, site, start, end, credit, costs)| Window {
            id,
            asset,
            site,
            start_s: start.0,
            end_s: end.0,
            credit: credit.map(|x| x.0),
            costs: budget(costs),
        })
        .collect()
}
fn sites(specs: Specs) -> Vec<Site> {
    specs
        .into_iter()
        .map(|(d, p)| Site {
            demand_s: d.0,
            priority: p.0,
        })
        .collect()
}
fn remaining(sites: &[Site]) -> Vec<Numeric> {
    sites.iter().map(|s| Numeric(s.demand_s)).collect()
}

#[rustler::nif(schedule = "DirtyCpu")]
fn providers(input: Vec<Row>, balances: Funds) -> NifResult<Vec<(usize, usize)>> {
    scheduling::eligible(&windows(input), &funds(balances)).map_err(|_| Error::BadArg)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn propose(
    input: Vec<Row>,
    specs: Specs,
    gaps: (Numeric, Numeric),
    limbs: bool,
    is_joint: bool,
    balances: Option<Funds>,
    later: Vec<usize>,
) -> NifResult<Output> {
    let rows = windows(input);
    let sites = sites(specs);
    let policy = Policy {
        separation_s: gaps.0 .0,
        site_change_s: gaps.1 .0,
        conversion: if limbs {
            Conversion::Limbs64
        } else {
            Conversion::Nearest
        },
    };
    let bs = balances.map(funds);
    let p = if is_joint {
        scheduling::joint(&rows, &sites, policy, bs.as_ref())
    } else {
        let capacity = if let Some(bs) = &bs {
            let asset = &rows.first().ok_or(Error::BadArg)?.asset;
            Some((bs.get(asset).ok_or(Error::BadArg)?, later.as_slice()))
        } else {
            None
        };
        scheduling::route(&rows, &sites, policy, capacity)
    }
    .map_err(|_| Error::BadArg)?;
    let method = match p.method() {
        Method::Joint => joint(),
        Method::Exact => exact(),
        Method::RowLimit => row_limit(),
        Method::SiteLimit => site_limit(),
        Method::LabelLimit => label_limit(),
    };
    Ok((
        method,
        p.bookings()
            .iter()
            .map(|b| (b.index, Numeric(b.credit_s)))
            .collect(),
        p.trimmed(),
        remaining(p.remaining()),
        Numeric(p.score()),
    ))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn debit(demand: Vec<Numeric>, accepted: Vec<(usize, Numeric)>) -> NifResult<Vec<Numeric>> {
    apply_debits(demand, accepted)
}

// Bound both lists before Rustler allocates the input vectors. The only
// elements are fixed-size numerical fields, with no strings or maps.
#[rustler::nif]
fn debit_small<'a>(demand: Term<'a>, accepted: Term<'a>) -> NifResult<Vec<Numeric>> {
    for mut list in [demand, accepted] {
        for _ in 0..32 {
            if list.is_empty_list() {
                break;
            }
            list = list.list_get_cell()?.1;
        }
        if !list.is_empty_list() {
            return Err(Error::BadArg);
        }
    }
    apply_debits(demand.decode()?, accepted.decode()?)
}

fn apply_debits(demand: Vec<Numeric>, accepted: Vec<(usize, Numeric)>) -> NifResult<Vec<Numeric>> {
    let sites: Vec<_> = demand
        .into_iter()
        .map(|d| Site {
            demand_s: d.0,
            priority: Number::Integer(0),
        })
        .collect();
    let debits: Vec<_> = accepted
        .into_iter()
        .map(|(site, n)| Debit { site, seconds: n.0 })
        .collect();
    scheduling::debit(&sites, &debits)
        .map(|s| remaining(&s))
        .map_err(|_| Error::BadArg)
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Scheduling.SharedDemand.Native");
