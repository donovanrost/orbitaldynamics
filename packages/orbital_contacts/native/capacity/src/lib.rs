use orbital_contacts_capacity::{pack as pack_groups, Group, Member, Source};
use rustler::{Atom, Binary, Error, NifResult};

rustler::atoms! { explicit, policy, station }

type Input<'a> = (
    Vec<(Binary<'a>, f64, Option<f64>)>,
    Vec<Binary<'a>>,
    Vec<Binary<'a>>,
);
type Output = (
    f64,
    f64,
    f64,
    Vec<(f64, Atom)>,
    Vec<usize>,
    Vec<usize>,
    Vec<usize>,
);

#[rustler::nif(schedule = "DirtyCpu")]
fn pack_batch(input: Vec<Input<'_>>, default: Option<f64>) -> NifResult<Vec<Output>> {
    pack(input, default)
}

#[rustler::nif]
fn pack_small(input: Vec<Input<'_>>, default: Option<f64>) -> NifResult<Vec<Output>> {
    pack(input, default)
}

fn pack(input: Vec<Input<'_>>, default: Option<f64>) -> NifResult<Vec<Output>> {
    let groups: Vec<_> = input
        .iter()
        .map(|(members, selected, deferred)| Group {
            members: members
                .iter()
                .map(|(id, capacity, demand)| Member {
                    id: id.as_slice(),
                    capacity: *capacity,
                    demand: *demand,
                })
                .collect(),
            selected: selected.iter().map(Binary::as_slice).collect(),
            deferred: deferred.iter().map(Binary::as_slice).collect(),
        })
        .collect();
    let results = pack_groups(&groups, default).map_err(|_| Error::BadArg)?;
    Ok(results
        .into_iter()
        .map(|p| {
            let requirements = p
                .requirements
                .into_iter()
                .map(|(d, source)| {
                    (
                        d,
                        match source {
                            Source::Explicit => explicit(),
                            Source::Default => policy(),
                            Source::Station => station(),
                        },
                    )
                })
                .collect();
            (
                p.capacity,
                p.used,
                p.unused,
                requirements,
                p.retained,
                p.promoted,
                p.limited,
            )
        })
        .collect())
}

rustler::init!("Elixir.Orbital.Contacts.ContactPlanning.ContactAllocation.CapacityPacking.Native");
