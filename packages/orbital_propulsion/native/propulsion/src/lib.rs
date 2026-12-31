use orbital_propulsion_system::{
    combine, LoadError, PointError, Reserve, Tank, Unit, Vector3, Volume, G0_M_S2,
};
use rustler::{Atom, Binary};

rustler::atoms! { cancelled, efficiency, invalid, insufficient, volume, rating, dry_mass, reserve, arithmetic }
rustler::init!("Elixir.Orbital.Propulsion.Native");

const NORMAL_BYTES: usize = 4096;

#[rustler::nif]
fn gravity() -> f64 {
    G0_M_S2
}

type Point = (f64, f64, f64, (f64, f64, f64));
type Points = Result<Vec<Point>, (usize, Atom)>;

#[rustler::nif]
fn points(input: Binary) -> Points {
    if input.len() > NORMAL_BYTES {
        return Err((0, invalid()));
    }
    combine_rows(input.as_slice())
}
#[rustler::nif(schedule = "DirtyCpu")]
fn points_dirty(input: Binary) -> Points {
    combine_rows(input.as_slice())
}

// Each mode starts with a unit count and efficiency followed by
// (thrust, Isp, x, y, z) words for each selected mounting.
fn combine_rows(input: &[u8]) -> Points {
    let (words, tail) = input.as_chunks::<8>();
    if !tail.is_empty() {
        return Err((0, invalid()));
    }
    let mut words = words.iter().copied();
    let mut points = Vec::new();
    let mut units = Vec::new();
    while let Some(header) = words.next() {
        let i = points.len();
        let count = u64::from_be_bytes(header);
        let mut number = || words.next().map(f64::from_be_bytes).ok_or((i, invalid()));
        let scale = number()?;
        units.clear();
        for _ in 0..count {
            let u = Unit::checked(
                number()?,
                number()?,
                Vector3([number()?, number()?, number()?]),
                f64::sqrt,
            )
            .ok_or((i, invalid()))?;
            units.push(u);
        }
        let p = combine(&units, scale, f64::sqrt).map_err(|e| {
            (
                i,
                match e {
                    PointError::Cancelled => cancelled(),
                    PointError::Efficiency => efficiency(),
                    PointError::Empty => invalid(),
                    PointError::Arithmetic => arithmetic(),
                },
            )
        })?;
        let [x, y, z] = p.axis_body().0;
        points.push((p.thrust_n(), p.isp_s(), p.mass_flow_kg_s(), (x, y, z)));
    }
    Ok(points)
}

type Inputs = (f64, f64, f64, Option<(f64, f64)>);
type Allocation = Result<(Vec<f64>, f64, f64, Option<f64>), Atom>;

#[rustler::nif]
fn allocate(inputs: Inputs, rows: Binary) -> Allocation {
    if rows.len() > NORMAL_BYTES {
        return Err(invalid());
    }
    load(inputs, rows.as_slice())
}
#[rustler::nif(schedule = "DirtyCpu")]
fn allocate_dirty(inputs: Inputs, rows: Binary) -> Allocation {
    load(inputs, rows.as_slice())
}

fn load((max_load_kg, dry, loaded, geometry): Inputs, input: &[u8]) -> Allocation {
    let tank = Tank {
        max_load_kg,
        volume: geometry.map(|(volume_m3, density_kg_m3)| Volume {
            volume_m3,
            density_kg_m3,
        }),
    };
    let (rows, tail) = input.as_chunks::<9>();
    if !tail.is_empty() {
        return Err(invalid());
    }
    let mut reserves = Vec::with_capacity(rows.len());
    for row in rows {
        let (&basis, bytes) = row.split_first().unwrap();
        let v = f64::from_be_bytes(bytes.try_into().unwrap());
        reserves.push(match basis {
            0 => Reserve::Kg(v),
            1 => Reserve::FractionOfMaxLoad(v),
            _ => return Err(invalid()),
        });
    }
    let mut masses = vec![0.; rows.len()];
    let pool = tank
        .load(dry, loaded, &reserves, &mut masses)
        .map_err(|e| match e {
            LoadError::InsufficientLoad => insufficient(),
            LoadError::Volume => volume(),
            LoadError::DryMass => dry_mass(),
            LoadError::Rating => rating(),
            LoadError::Reserve => reserve(),
            LoadError::OutputLength => invalid(),
            LoadError::Arithmetic => arithmetic(),
        })?;
    Ok((
        masses,
        pool.balance().floor_kg(),
        pool.balance().usable_kg(),
        pool.ullage_m3(),
    ))
}
