use orbital_ephemeris_wire as decode;
use orbital_astro_ephemeris::{Error, Output, Tdb, V};
use rustler::{Encoder, Env, ListIterator, Term};

rustler::atoms! {ok,error,outside_ephemeris_coverage,scalar}

fn vector([x, y, z]: V) -> (f64, f64, f64) {
    (x, y, z)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn batch<'a>(env: Env<'a>, handle: Term<'a>, times: Term<'a>) -> Term<'a> {
    let fallback = || scalar().encode(env);
    let (Ok(source), Ok(count), Ok(times)) = (
        decode::source(handle),
        times.list_length(),
        times.decode::<ListIterator>(),
    ) else {
        return fallback();
    };
    let m = source.metadata();
    let mut rows = Vec::with_capacity(count);
    for term in times {
        let outside = || {
            (
                error(),
                (outside_ephemeris_coverage(), m.target, m.observer, term),
            )
                .encode(env)
        };
        let t = if term.is_float() {
            term.decode::<f64>().unwrap()
        } else if term.is_number() {
            let Ok(n) = term.decode::<i64>() else {
                return fallback();
            };
            if n.unsigned_abs() > 1 << 53 {
                return fallback();
            }
            n as f64
        } else {
            rows.push(outside());
            continue;
        };
        let row = match m.output {
            Output::Position => source
                .position(Tdb(t))
                .map(|r| (ok(), vector(r)).encode(env)),
            Output::State => source
                .state(Tdb(t))
                .map(|(r, v)| (ok(), (vector(r), vector(v))).encode(env)),
        };
        rows.push(match row {
            Ok(value) => value,
            Err(Error::Coverage { .. }) => outside(),
            Err(_) => return fallback(),
        });
    }
    rows.encode(env)
}
rustler::init!("Elixir.Orbital.Astro.Environment.Ephemeris.Native");
