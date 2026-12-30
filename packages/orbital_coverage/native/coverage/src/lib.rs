mod geometry;
mod statistics;
use geometry::{Member, Pose, Sensor, Site};
use orbital_trajectory::{
    ephemeris::{Clock, Frame},
    reference_arc::ReferenceArc,
};
use rustler::{Binary, Error, NifResult};
use statistics::{Output, Row, Series, Stats};

fn rows<const N: usize>(b: Binary) -> NifResult<Vec<[f64; N]>> {
    decode::<N>(&b)?.collect()
}

fn decode<const N: usize>(
    b: &[u8],
) -> NifResult<impl ExactSizeIterator<Item = NifResult<[f64; N]>> + '_> {
    if b.is_empty() || !b.len().is_multiple_of(N * 8) {
        return Err(Error::BadArg);
    }
    Ok(b.chunks_exact(N * 8).map(|r| {
        let a =
            std::array::from_fn(|i| f64::from_be_bytes(r[i * 8..i * 8 + 8].try_into().unwrap()));
        if a.iter().all(|x| x.is_finite()) {
            Ok(a)
        } else {
            Err(Error::BadArg)
        }
    }))
}

#[derive(Default)]
struct Counts {
    candidates: u64,
    hits: u64,
    changes: u64,
    evals: u64,
}
struct Search<'a> {
    sites: &'a [Site],
    rings: Vec<geometry::Ring>,
    tol: f64,
    step: f64,
    duration: f64,
    steps: usize,
    indexed: bool,
    counts: Counts,
    stats: Vec<Stats>,
    starts: Vec<Option<f64>>,
    seen: Vec<bool>,
    previous: Vec<usize>,
    current: Vec<usize>,
}

// Safeguarded quadratic interpolation. Probe at least half a tolerance
// from either endpoint, falling back to bisection on slow contraction.
fn root(
    m: &Member,
    site: &Site,
    span: (f64, f64),
    poses: (&Pose, &Pose),
    tol: f64,
    c: &mut Counts,
) -> Option<f64> {
    c.changes += 1;
    let (mut a, mut b) = span;
    if b - a <= tol {
        return Some((a + b) * 0.5);
    }
    let mut x = site.margin(poses.0, m.sensor);
    let mut y = site.margin(poses.1, m.sensor);
    if x == 0. {
        return Some(a);
    }
    if y == 0. {
        return Some(b);
    }
    let mut n = 0;
    let mut curvature = 0.;
    while b - a > tol {
        // Fit a quadratic to the bracket and the last discarded point.
        // Rationalizing the root avoids cancellation near either edge.
        let width = b - a;
        let u = if n < 6 {
            let slope = (y - x) / width;
            let linear = slope - curvature * width;
            let det = linear * linear - 4. * curvature * x;
            let denom = linear + det.sqrt().copysign(slope);
            let guess = if denom.is_finite() && denom != 0. {
                a - 2. * x / denom
            } else {
                a - x / slope
            };
            guess.clamp(a + tol * 0.49, b - tol * 0.49)
        } else {
            (a + b) * 0.5
        };
        let z = site.margin(&m.pose(u)?, m.sensor);
        n += 1;
        c.evals += 1;
        if z == 0. {
            return Some(u);
        }
        curvature = ((y - z) / (b - u) - (z - x) / (u - a)) / width;
        if (x >= 0.) == (z >= 0.) {
            a = u;
            x = z
        } else {
            b = u;
            y = z
        }
    }
    Some((a + b) * 0.5)
}

impl Search<'_> {
    fn member(&mut self, m: &Member, first: usize, last: usize) -> Option<()> {
        let mut a = first as f64 * self.step;
        let mut prev = m.pose(a)?;
        for k in first..=last {
            let b = if k == self.steps {
                self.duration
            } else {
                k as f64 * self.step
            };
            let p = if k == first { prev } else { m.pose(b)? };
            let mut visit = |i: usize| {
                let site = &self.sites[i];
                self.counts.candidates += 1;
                if site.margin(&p, m.sensor) >= 0. {
                    self.counts.hits += 1;
                    if self.starts[i].is_none() {
                        self.starts[i] = Some(if k == first {
                            a
                        } else {
                            root(m, site, (a, b), (&prev, &p), self.tol, &mut self.counts)?
                        });
                    }
                    self.seen[i] = true;
                    self.current.push(i);
                }
                Some(())
            };
            if self.indexed {
                p.candidates(m.sensor, self.sites, &self.rings, visit)?
            } else {
                (0..self.sites.len()).try_for_each(&mut visit)?
            }
            for i in self.previous.drain(..) {
                if !self.seen[i] {
                    let end = root(
                        m,
                        &self.sites[i],
                        (a, b),
                        (&prev, &p),
                        self.tol,
                        &mut self.counts,
                    )?;
                    self.stats[i].push((self.starts[i].take().unwrap(), end));
                }
            }
            for &i in &self.current {
                self.seen[i] = false
            }
            std::mem::swap(&mut self.previous, &mut self.current);
            a = b;
            prev = p;
        }
        for i in self.previous.drain(..) {
            self.stats[i].push((self.starts[i].take().unwrap(), a));
        }
        Some(())
    }
}
type ResultRows = (Vec<Row>, Vec<Series>, (u64, u64, u64, u64));
type Controls = (f64, f64, f64, f64, usize, bool, bool);
#[rustler::nif(schedule = "DirtyCpu")]
fn scan(
    shells: Vec<(Binary, Binary)>,
    frames: Binary,
    points: Binary,
    params: Binary,
    (duration, step, tol, output, bands, save, indexed): Controls,
) -> NifResult<ResultRows> {
    let frames = rows::<12>(frames)?;
    let sensor = Sensor::new(rows(params)?[0]);
    let sites: Vec<_> = rows(points)?.into_iter().map(Site::new).collect();
    let n = sites.len();
    if !(duration > 0.
        && duration <= 2678400.
        && step >= 0.01
        && tol >= 1e-6
        && output >= 0.1
        && duration / output <= 1000000.
        && (1..=180).contains(&bands)
        && duration / output * bands as f64 <= 2000000.
        && frames.len() >= (duration / 10.) as usize + 2
        && sites.iter().all(|s| s.band < bands))
    {
        return Err(Error::BadArg);
    }
    let steps = (duration / step).ceil() as usize;
    let mut search = Search {
        steps,
        sites: &sites,
        rings: geometry::rings(&sites),
        tol,
        step,
        duration,
        indexed,
        counts: Counts::default(),
        stats: (0..n).map(|_| Stats::default()).collect(),
        starts: vec![None; n],
        seen: vec![false; n],
        previous: vec![],
        current: vec![],
    };
    let times: Vec<_> = (0..(duration / output).ceil() as usize)
        .map(|k| k as f64 * output)
        .chain([duration])
        .collect();
    let mut out = Output {
        series: vec![(vec![0.; times.len()], vec![0.; times.len()]); bands],
        times,
        save,
    };
    // Decode the shared knots once. Borrow member bytes until each
    // offset can be bound directly to its final knot slice.
    let mut fleet = Vec::with_capacity(shells.len());
    for (arc, members) in shells {
        fleet.push((rows::<6>(arc)?, members));
    }
    const ARC_SPACING_S: f64 = 10.;
    let mut bound = Vec::with_capacity(fleet.iter().map(|(_, members)| members.len() / 24).sum());
    for (arc, members) in &fleet {
        for offset in decode::<3>(members)? {
            let offset = offset?;
            if offset[0] < 0. || (duration + offset[0]) / ARC_SPACING_S >= (arc.len() - 1) as f64 {
                return Err(Error::BadArg);
            }
            bound.push(
                ReferenceArc::new(
                    arc,
                    ARC_SPACING_S,
                    orbital_trajectory::reference_arc::Member {
                        delay_s: offset[0],
                        cos: offset[1],
                        sin: offset[2],
                    },
                    Frame::Eme2000,
                    Clock::Local,
                )
                .map_err(|_| Error::BadArg)?,
            );
        }
    }
    // Share the last sample across adjacent chunks. Open spans are
    // merged across this exact common endpoint by the per-site reducer.
    let chunk = (3600. / step).clamp(1., 4096.) as usize;
    for first in (0..steps).step_by(chunk) {
        for &arc in &bound {
            let member = Member {
                arc,
                frames: &frames,
                sensor: &sensor,
            };
            search
                .member(&member, first, (first + chunk).min(steps))
                .ok_or(Error::BadArg)?;
        }
        for (st, site) in search.stats.iter_mut().zip(&sites) {
            st.flush(site, &mut out)
        }
    }
    let rows = search
        .stats
        .into_iter()
        .zip(&sites)
        .map(|(st, site)| st.finish(site, &mut out))
        .collect();
    let c = search.counts;
    Ok((rows, out.series, (c.candidates, c.hits, c.changes, c.evals)))
}
rustler::init!("Elixir.Orbital.Coverage.Native");
