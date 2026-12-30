use super::{integer, row, wire, Four, Matrix, Packed, Vec3};
use orbital_orientation::{
    Axes, Direction, Epoch, Fixed, Instant, Kinematic, Leaps, Order, Predicted, Rates, Scale,
    StateTime, Table,
};
use rustler::{Binary, Env, NewBinary};

type Motion = (f64, Four, Option<i64>);
type Route = (u8, bool, bool, bool);
type State = (Vec3, Vec3);
type Split = (i64, i64);
type Output = (Matrix, Vec3, Split, Split, Option<State>);

struct Query<'a> {
    table: Table<'a>,
    leaps: Leaps<'a>,
    fixed: Option<Fixed>,
    predicted: Predicted,
    scale: Scale,
    axes: Axes,
    direction: Direction,
}

impl<'a> Query<'a> {
    fn new(
        (header, cip, days, fixed, leaps): Packed<'a>,
        (code, eme, inverse, reject): Route,
        motion: Option<Motion>,
    ) -> Option<Self> {
        let fixed = match (wire::fixed(fixed.as_slice())?, motion) {
            (Some(eop), Some((ut1_rate, (x, y, dx, dy), tai_minus_utc_s))) => Some(Fixed {
                eop,
                rates: Rates {
                    ut1_rate,
                    pole_rad_s: [x, y, dx, dy],
                },
                tai_minus_utc_s,
            }),
            (None, None) => None,
            _ => return None,
        };
        Some(Self {
            table: wire::table(header.as_slice(), cip.as_slice(), days.as_slice())?,
            leaps: wire::leaps(leaps.as_slice())?,
            fixed,
            predicted: if reject {
                Predicted::Reject
            } else {
                Predicted::Accept
            },
            scale: wire::scale_with_tdb(code)?,
            axes: if eme { Axes::Eme2000 } else { Axes::Gcrf },
            direction: if inverse {
                Direction::Inverse
            } else {
                Direction::Forward
            },
        })
    }
    fn prepare(&self, label: Instant, order: Order) -> Option<(Kinematic, StateTime)> {
        let at = self
            .table
            .resolve_state(
                Epoch {
                    label,
                    scale: self.scale,
                },
                self.fixed,
                &self.leaps,
                self.predicted,
            )
            .ok()?;
        let tr = self
            .table
            .kinematic(at, self.axes, self.direction, order)
            .ok()?;
        Some((tr, at))
    }
}

#[rustler::nif]
fn prepare_state(
    data: Packed,
    route: Route,
    motion: Option<Motion>,
    (sec, fs): Split,
    state: Option<State>,
) -> Option<Output> {
    let q = Query::new(data, route, motion)?;
    let order = if state.is_some() {
        Order::Tree
    } else {
        Order::Prepared
    };
    let (tr, t) = q.prepare(Instant { sec, fs }, order)?;
    let result = if let Some((r, v)) = state {
        let (p, u) = tr.apply(r.into(), v.into());
        if !p.iter().chain(&u).all(|x| x.is_finite()) {
            return None;
        }
        Some((p.into(), u.into()))
    } else {
        None
    };
    let [a, b, c] = tr.matrix;
    Some((
        (a.into(), b.into(), c.into()),
        tr.omega.into(),
        (t.tt.sec, t.tt.fs),
        (t.ut1.sec, t.ut1.fs),
        result,
    ))
}

fn label(bytes: &[u8]) -> Instant {
    Instant {
        sec: integer(bytes),
        fs: integer(&bytes[8..]),
    }
}

fn states<'a>(
    env: Env<'a>,
    data: Packed,
    route: Route,
    motion: Option<Motion>,
    times: Binary,
    points: Binary,
    limit: usize,
) -> Option<Binary<'a>> {
    let n = times.len() / 16;
    if n > limit || times.len() != 16 * n || points.len() != 48 * n {
        return None;
    }
    let q = Query::new(data, route, motion)?;
    let mut out = NewBinary::new(env, 48 * n);
    for ((ts, rv), dst) in times
        .chunks_exact(16)
        .zip(points.chunks_exact(48))
        .zip(out.as_mut_slice().chunks_exact_mut(48))
    {
        let (tr, _) = q.prepare(label(ts), Order::Prepared)?;
        let (r, v) = tr.apply(row(rv), row(&rv[24..]));
        for (bytes, x) in dst.chunks_exact_mut(8).zip(r.into_iter().chain(v)) {
            if !x.is_finite() {
                return None;
            }
            bytes.copy_from_slice(&x.to_ne_bytes());
        }
    }
    Some(out.into())
}

#[rustler::nif]
fn small_states<'a>(
    env: Env<'a>,
    data: Packed,
    route: Route,
    motion: Option<Motion>,
    times: Binary,
    points: Binary,
) -> Option<Binary<'a>> {
    states(env, data, route, motion, times, points, 128)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn batch_states<'a>(
    env: Env<'a>,
    data: Packed,
    route: Route,
    motion: Option<Motion>,
    times: Binary,
    points: Binary,
) -> Option<Binary<'a>> {
    states(env, data, route, motion, times, points, 4096)
}

#[rustler::nif]
fn tt_bounds(times: Binary, offsets: Binary) -> Option<(f64, f64)> {
    if times.is_empty() || times.len() > 128 * 17 || times.len() % 17 != 0 {
        return None;
    }
    let leaps = wire::leaps(&offsets)?;
    let mut lo = f64::INFINITY;
    let mut hi = f64::NEG_INFINITY;
    for ts in times.chunks_exact(17) {
        let epoch = Epoch {
            scale: wire::scale_with_tdb(ts[0])?,
            label: label(&ts[1..]),
        };
        let tt = epoch.convert(Scale::Tt, &leaps).ok()?.label.project();
        lo = lo.min(tt);
        hi = hi.max(tt);
    }
    Some((lo, hi))
}
