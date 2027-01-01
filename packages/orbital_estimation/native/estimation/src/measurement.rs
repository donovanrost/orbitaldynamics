//! Transport for prepared measurements. No time conversion or model selection.
use orbital_estimation_measurement as m;
use rustler::{Atom, Binary, Encoder, Env, ListIterator, Term};

rustler::atoms! {
    ok, invalid, error, invalid_covariance, arithmetic, malformed,
    coincident_station, below_mask, light_time_not_converged, singular_angles,
    refraction_below_horizon, troposphere_below_horizon,
    downlink, two_way, three_way, receive, transmit, half, round_trip,
    range, range_rate, integrated_rate, azel, radec
}

fn failure(env: Env<'_>, reason: m::Error) -> Term<'_> {
    use m::{Error::*, Invalid as Why};
    match reason {
        Invalid(why) => (
            invalid(),
            match why {
                Why::CoincidentStation => coincident_station(),
                Why::BelowMask => below_mask(),
                Why::LightTimeNotConverged => light_time_not_converged(),
                Why::SingularAngles => singular_angles(),
                Why::RefractionBelowHorizon => refraction_below_horizon(),
                Why::TroposphereBelowHorizon => troposphere_below_horizon(),
            },
        )
            .encode(env),
        InvalidCovariance => (error(), invalid_covariance()).encode(env),
        Overflow => arithmetic().encode(env),
        Malformed | MissingState => malformed().encode(env),
    }
}

type Triple = (f64, f64, f64);
type Pv = (Triple, Triple);
fn state(((a, b, c), (d, e, f)): Pv) -> m::State {
    [a, b, c, d, e, f]
}
type FixInput = (
    (Triple, Triple, Triple),
    Triple,
    Option<Pv>,
    Vec<f64>,
    Vec<Vec<f64>>,
);

fn fix<'a, const N: usize>(
    env: Env<'a>,
    t: m::Transform,
    x: Vec<f64>,
    rows: Vec<Vec<f64>>,
) -> Result<Term<'a>, m::Error> {
    let mut covariance = [[0.; N]; N];
    if rows.len() != N {
        return Err(m::Error::Malformed);
    }
    for (out, row) in covariance.iter_mut().zip(rows) {
        *out = row.try_into().map_err(|_| m::Error::Malformed)?;
    }
    let f = t.prepare(x.try_into().map_err(|_| m::Error::Malformed)?, covariance)?;
    let matrix = |a: &[[f64; N]; N], lower: bool| {
        a.iter()
            .enumerate()
            .map(|(i, r)| r[..if lower { i + 1 } else { N }].encode(env))
            .collect::<Vec<_>>()
    };
    Ok((
        ok(),
        &f.observed[..],
        matrix(&f.covariance, false),
        matrix(&f.inverse, false),
        matrix(&f.raw_lower, true),
    )
        .encode(env))
}

fn fixes<'a>(env: Env<'a>, items: impl Iterator<Item = Term<'a>>) -> Vec<Term<'a>> {
    items
        .map(|item| {
            let Ok(((a, b, d), omega, offset, x, cov)) = item.decode::<FixInput>() else {
                return malformed().encode(env);
            };
            let rotation = m::Kinematic {
                matrix: [a.into(), b.into(), d.into()],
                omega: omega.into(),
            };
            let t = m::Transform {
                rotation,
                offset: offset.map(state),
            };
            match x.len() {
                3 => fix::<3>(env, t, x, cov),
                6 => fix::<6>(env, t, x, cov),
                _ => Err(m::Error::Malformed),
            }
            .unwrap_or_else(|err| failure(env, err))
        })
        .collect()
}

#[rustler::nif]
fn gnss_small<'a>(env: Env<'a>, items: ListIterator<'a>) -> rustler::NifResult<Vec<Term<'a>>> {
    // Keep the normal scheduler bounded even if the internal caller changes.
    let inputs: Vec<_> = items.take(17).collect();
    if inputs.len() > 16 {
        return Err(rustler::Error::BadArg);
    }
    Ok(fixes(env, inputs.into_iter()))
}
#[rustler::nif(schedule = "DirtyCpu")]
fn gnss_batch<'a>(env: Env<'a>, items: ListIterator<'a>) -> Vec<Term<'a>> {
    fixes(env, items)
}

struct Reader<'a>(&'a [u8]);
impl Reader<'_> {
    fn number(&mut self) -> Result<f64, m::Error> {
        let (word, rest) = self.0.split_first_chunk().ok_or(m::Error::Malformed)?;
        self.0 = rest;
        let x = f64::from_le_bytes(*word);
        if x.is_finite() {
            Ok(x)
        } else {
            Err(m::Error::Malformed)
        }
    }
    fn vector<const N: usize>(&mut self) -> Result<[f64; N], m::Error> {
        let mut v = [0.; N];
        for x in &mut v {
            *x = self.number()?;
        }
        Ok(v)
    }
    fn coefficients(&mut self) -> Result<[[f64; 2]; 3], m::Error> {
        Ok([self.vector()?, self.vector()?, self.vector()?])
    }
}
fn site(data: Binary<'_>) -> Result<m::Site, m::Error> {
    let (&flags, bytes) = data.as_slice().split_first().ok_or(m::Error::Malformed)?;
    if flags > 7 {
        return Err(m::Error::Malformed);
    }
    let mut r = Reader(bytes);
    let s = m::Site {
        origin: r.vector()?,
        velocity: r.vector()?,
        east: r.vector()?,
        north: r.vector()?,
        up: r.vector()?,
        omega: r.vector()?,
        axis: r.vector()?,
        spin: r.number()?,
        min_sin: r.number()?,
        mu: r.number()?,
        j2: r.number()?,
        radius: r.number()?,
        height: r.number()?,
        drift: if flags & 1 != 0 {
            Some(r.vector()?)
        } else {
            None
        },
        atmosphere: if flags & 2 != 0 {
            Some(m::Atmosphere {
                hydro: r.coefficients()?,
                wet: r.coefficients()?,
                dry_delay: r.vector()?,
                wet_delay: r.vector()?,
                height: r.number()?,
            })
        } else {
            None
        },
        refraction: flags & 4 != 0,
    };
    if !r.0.is_empty() {
        return Err(m::Error::Malformed);
    }
    Ok(s)
}
type Sample<'a> = (Binary<'a>, Option<Binary<'a>>, Pv);
struct Event {
    rx: m::Site,
    tx: Option<m::Site>,
    x: m::State,
}
impl Event {
    fn decode((rx, tx, x): Sample<'_>) -> Result<Self, m::Error> {
        Ok(Self {
            rx: site(rx)?,
            tx: tx.map(site).transpose()?,
            x: state(x),
        })
    }
    fn endpoint(
        &self,
        (path, tag, scale): (Atom, Atom, Atom),
    ) -> Result<m::Endpoint<'_>, m::Error> {
        let tag = if tag == receive() {
            m::Tag::Receive
        } else if tag == transmit() {
            m::Tag::Transmit
        } else {
            return Err(m::Error::Malformed);
        };
        let path =
            if path == downlink() && scale == rustler::types::atom::nil() && self.tx.is_none() {
                m::Path::Downlink
            } else {
                let scale = if scale == half() {
                    m::Scale::Half
                } else if scale == round_trip() {
                    m::Scale::RoundTrip
                } else {
                    return Err(m::Error::Malformed);
                };
                if path == two_way() && self.tx.is_none() {
                    m::Path::TwoWay(scale)
                } else if path == three_way() {
                    m::Path::ThreeWay(scale, self.tx.as_ref().ok_or(m::Error::Malformed)?)
                } else {
                    return Err(m::Error::Malformed);
                }
            };
        Ok(m::Endpoint {
            receiver: &self.rx,
            path,
            tag,
        })
    }
}
type Request<'a> = (
    Atom,
    (Atom, Atom, Atom),
    Sample<'a>,
    Option<(Sample<'a>, f64)>,
);
fn predict((kind, config, first, last): Request<'_>) -> Result<m::Prediction, m::Error> {
    let a = Event::decode(first)?;
    let at = a.endpoint(config)?;
    if kind == integrated_rate() {
        let (last, dt) = last.ok_or(m::Error::Malformed)?;
        let b = Event::decode(last)?;
        return m::integrated_rate((at, a.x), (b.endpoint(config)?, b.x), dt);
    }
    if last.is_some() {
        return Err(m::Error::Malformed);
    }
    let kind = if kind == range() {
        m::Kind::Range
    } else if kind == range_rate() {
        m::Kind::RangeRate
    } else if kind == azel() {
        m::Kind::AzEl
    } else if kind == radec() {
        m::Kind::RaDec
    } else {
        return Err(m::Error::Malformed);
    };
    at.evaluate(kind, a.x)
}
#[rustler::nif]
fn station_observation<'a>(env: Env<'a>, input: Term<'a>) -> Term<'a> {
    let rows = |a: Vec<m::State>| a.into_iter().map(|r| r[..].encode(env)).collect::<Vec<_>>();
    match input
        .decode::<Request>()
        .map_err(|_| m::Error::Malformed)
        .and_then(predict)
    {
        Ok(p) => (ok(), p.values, rows(p.start), p.end.map(rows)).encode(env),
        Err(reason) => failure(env, reason),
    }
}
