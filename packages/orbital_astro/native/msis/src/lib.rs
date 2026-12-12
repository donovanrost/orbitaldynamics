//! Effective neutral drag density from the NRL February 2002 parameter set.
mod harmonics;
mod profile;
use harmonics::{activity, lower, upper, Context};
use profile::{geo, Profile};
use std::primitive::f64;
include!(concat!(env!("OUT_DIR"), "/tables.rs"));
fn cos(x: f64) -> f64 {
    x.cos()
}
fn sin(x: f64) -> f64 {
    x.sin()
}
fn mix(i: usize, j: usize) -> f64 {
    PK1[(j - 1) * 25 + i - 1]
}
fn par(i: usize, j: usize) -> f64 {
    PDM[i * 10 + j - 1]
}
fn variation(ctx: &Context, p: &[f64]) -> f64 {
    upper(ctx, p, activity(ctx, p))
}
fn coefficient(ctx: &Context, p: &[f64], scale: f64, vary: bool) -> f64 {
    scale * p[0] * (1.0 + if vary { variation(ctx, p) } else { 0.0 })
}
struct Thermal {
    gravity: f64,
    radius: f64,
    tinf: f64,
    tlb: f64,
    s: f64,
    join: f64,
    base: f64,
    profile: Profile,
    nodes: [(f64, f64); 5],
    grad72: f64,
}
impl Thermal {
    fn new(ctx: &Context, z: f64, gravity: f64, radius: f64) -> Self {
        let join = mix(16, 2);
        let tinf = coefficient(ctx, TEMPERATURE, PTM[0], z > join);
        let gradient = coefficient(ctx, GRADIENT, PTM[3], z > 72.5);
        let a = activity(ctx, BOUNDARY_TEMPERATURE);
        let tlb = PTM[1] * BOUNDARY_TEMPERATURE[0] * (1.0 + upper(ctx, BOUNDARY_TEMPERATURE, a));
        let s = gradient / (tinf - tlb);
        let base = PTM[5];
        let ta = tinf - (tinf - tlb) * (-s * geo(join, base, radius)).exp();
        let dt = (tinf - ta) * s * ((radius + base) / (radius + join)).powf(2.0);
        let vary = |p: &[f64]| if z < 300.0 { lower(ctx, p, a) } else { 0.0 };
        let mut nodes = [(join, ta); 5];
        for (k, (height, i, p)) in [
            (110., 6, TEMP110),
            (100., 2, TEMP100),
            (90., 7, TEMP90),
            (72.5, 4, TEMP72),
        ]
        .iter()
        .enumerate()
        {
            nodes[k + 1] = (*height, PTM[*i] * p[0] / (1.0 - vary(p)));
        }
        let grad72 = PTM[8]
            * GRAD72[0]
            * (1.0 + vary(GRAD72))
            * (nodes[4].1 / (PTM[4] * TEMP72[0])).powf(2.0);
        let profile = Profile::new(&nodes, dt, grad72, radius);
        Self {
            gravity,
            radius,
            tinf,
            tlb,
            s,
            join,
            base,
            profile,
            nodes,
            grad72,
        }
    }
    fn densu(&self, z: f64, mass: f64, alpha: f64) -> f64 {
        let zg = geo(z.max(self.join), self.base, self.radius);
        let t = self.tinf - (self.tinf - self.tlb) * (-self.s * zg).exp();
        let gamma = mass * self.gravity
            / ((1.0 + self.base / self.radius).powf(2.0) * self.s * 831.4 * self.tinf);
        let d = (self.tlb / t).powf(1.0 + alpha + gamma) * (-self.s * gamma * zg).exp().min(50.0);
        if z >= self.join {
            d
        } else {
            let (tz, f) = self.profile.evaluate(z, mass, self.gravity);
            d * f * (t / tz).powf(alpha)
        }
    }
}
struct Gas {
    density: f64,
    bound: Option<f64>,
    mixed: f64,
}
fn species(ctx: &Context, p: &Thermal, z: f64, branch: f64, i: usize, h: f64) -> Gas {
    let (mass, alpha, coeff, limit) = [
        (4., -0.38, HELIUM, 200.),
        (16., 0., OXYGEN, 300.),
        (28., 0., NITROGEN2, 160.),
        (32., 0., OXYGEN2, 250.),
        (40., 0.17, ARGON, 240.),
        (1., -0.38, HYDROGEN, 320.),
        (14., 0., NITROGEN, 450.),
    ][i];
    let base = par(i, 1) * coeff[0] * variation(ctx, coeff).exp();
    let diff = base * p.densu(z, mass, alpha);
    let mut gas = Gas {
        density: diff,
        bound: None,
        mixed: 0.0,
    };
    if branch <= limit || i == 2 {
        let xmm = par(2, 5);
        let b = base * p.densu(par(i, 3) * h, mass - xmm, alpha - 1.0);
        gas.bound = Some(b);
        if branch <= limit {
            gas.mixed = b * p.densu(z, xmm, 0.0);
            let a = par(2, 4) * mix(6, 2) / (xmm - mass);
            let y = a * (gas.mixed / diff).ln();
            gas.density = if y < -10.0 {
                diff
            } else if y > 10.0 {
                gas.mixed
            } else {
                diff * (1.0 + y.exp()).powf(1.0 / a)
            };
        }
    }
    gas
}
fn ccor(z: f64, target: f64, h: f64, center: f64) -> f64 {
    let e = (z - center) / h;
    if e > 70.0 {
        1.0
    } else if e < -70.0 {
        target.exp()
    } else {
        (target / (1.0 + e.exp())).exp()
    }
}
fn ccor2(z: f64, target: f64, h: f64, center: f64, h2: f64) -> f64 {
    let a = (z - center) / h;
    let b = (z - center) / h2;
    if a.max(b) > 70.0 {
        1.0
    } else if a.max(b) < -70.0 {
        target.exp()
    } else {
        (target / (1.0 + 0.5 * (a.exp() + b.exp()))).exp()
    }
}
fn correction(i: usize, z: f64, bound: Option<f64>, n2: f64, dfa: f64) -> f64 {
    if i == 3 {
        let molecular = bound.map_or(1.0, |b| {
            ccor(
                z,
                (n2 * par(3, 2) / b).ln(),
                par(3, 6) * mix(8, 2),
                par(3, 5) * mix(7, 2),
            )
        });
        return molecular
            * ccor2(
                z,
                par(3, 4) * mix(24, 2) * (1.0 + mix(24, 1) * dfa),
                par(3, 8) * mix(23, 2),
                par(3, 7) * mix(22, 2),
                par(3, 8) * mix(23, 1),
            );
    }
    let Some(b) = bound else { return 1.0 };
    if i == 1 {
        return ccor2(
            z,
            par(1, 2) * mix(17, 2) * (1.0 + mix(24, 1) * dfa),
            par(1, 6) * mix(4, 2),
            par(1, 5) * mix(3, 2),
            par(1, 6) * mix(5, 2),
        ) * ccor(
            z,
            par(1, 4) * mix(15, 2),
            par(1, 8) * mix(14, 2),
            par(1, 7) * mix(13, 2),
        );
    }
    let (offset, group, ratio, chem) = match i {
        0 => (1, 2, 1.0, 1.0),
        4 => (9, 2, 1.0, 1.0),
        5 => (
            11,
            2,
            mix(18, 2).abs(),
            ccor(
                z,
                par(i, 4) * mix(21, 2),
                par(i, 8) * mix(20, 2),
                par(i, 7) * mix(19, 2),
            ),
        ),
        6 => (
            1,
            1,
            mix(3, 1).abs(),
            ccor(
                z,
                par(i, 4) * mix(6, 1),
                par(i, 8) * mix(5, 1),
                par(i, 7) * mix(4, 1),
            ),
        ),
        _ => unreachable!(),
    };
    chem * ccor(
        z,
        (n2 * par(i, 2) * ratio / b).ln(),
        par(i, 6) * mix(offset + 1, group),
        par(i, 5) * mix(offset, group),
    )
}
fn anomalous(ctx: &Context, p: &mut Thermal, z: f64) -> f64 {
    let temp = par(7, 10) * mix(7, 1);
    let scale = 831.4 * temp * (1.0 + par(7, 5) / p.radius).powf(2.0) / (16.0 * p.gravity);
    let base = par(7, 1) * ANOMALOUS_OXYGEN[0] * variation(ctx, ANOMALOUS_OXYGEN).exp();
    p.tinf = temp;
    p.tlb = temp;
    if z < p.join {
        p.nodes[0] = (p.join, temp);
        p.profile = Profile::new(&p.nodes, 0.0, p.grad72, p.radius)
    }
    base * p.densu(z, 16.0, 0.0)
        * (-par(7, 6) / scale * ((-(z - par(7, 5)) / par(7, 6)).exp() - 1.0)).exp()
}
fn lower_density(ctx: &Context, p: &Thermal, z: f64, branch: f64, n2: &Gas, d: &[f64; 7]) -> f64 {
    let active = activity(
        ctx,
        if branch < 62.5 {
            NITROGEN2
        } else {
            ANOMALOUS_OXYGEN
        },
    );
    let mut temps = [0.; 7];
    for (i, c) in [TEMP55, TEMP45, TEMP32, TEMP20, TEMP15, TEMP10, TEMP0]
        .iter()
        .enumerate()
    {
        temps[i] = c[0] * PAVGM[i] / (1.0 - lower(ctx, c, active));
    }
    let [t55, t45, t32, t20, t15, t10, t0] = temps;
    let grad = |c: &[f64], i: usize, t: f64, nom: f64| {
        c[0] * PAVGM[i] * (1.0 + lower(ctx, c, active)) * (t / nom).powf(2.0)
    };
    let g32 = grad(GRAD32, 8, t32, TEMP32[0] * PAVGM[2]);
    let middle = Profile::new(
        &[(72.5, p.nodes[4].1), (55., t55), (45., t45), (32.5, t32)],
        p.grad72,
        g32,
        p.radius,
    );
    let (_, mut factor) =
        middle.evaluate(if branch >= 32.5 { z } else { 32.5 }, par(2, 5), p.gravity);
    if branch < 32.5 {
        let g0 = grad(GRAD0, 7, t0, TEMP0[0] * PAVGM[6]);
        let low = Profile::new(
            &[(32.5, t32), (20., t20), (15., t15), (10., t10), (0., t0)],
            g32,
            g0,
            p.radius,
        );
        factor *= low.evaluate(z, par(2, 5), p.gravity).1;
    }
    let blend = if branch >= 62.5 {
        (z - 62.5) / 10.0
    } else {
        0.0
    };
    let nitrogen = n2.mixed * factor * (1.0 + (n2.density / n2.mixed - 1.0) * blend);
    let ratio = |i| par(i, 2) * (1.0 + (d[i] / (n2.density * par(i, 2)) - 1.0) * blend);
    nitrogen * (28.0 + 4.0 * ratio(0) + 32.0 * ratio(3) + 40.0 * ratio(4))
}
#[rustler::nif]
fn loaded() -> bool {
    true
}
#[rustler::nif]
fn kernel(
    day: f64,
    sec: f64,
    alt: f64,
    location: (f64, f64, f64),
    flux: (f64, f64),
    ap: (f64, f64, f64, f64, f64, f64, f64),
    storm: bool,
    nominal: f64,
) -> f64 {
    let (lat, lon, lst) = location;
    let ctx = harmonics::prepare(
        day,
        sec,
        lat,
        lon,
        lst,
        flux.0,
        flux.1,
        [ap.0, ap.1, ap.2, ap.3, ap.4, ap.5, ap.6],
        storm,
    );
    let c = (2.0 * 0.0174533 * lat).cos();
    let gravity = 980.616 * (1.0 - 0.0026373 * c);
    let radius = 2.0e-5 * gravity / (3.085462e-6 + 2.27e-9 * c);
    let z = if nominal >= 72.5 { alt } else { 72.5 };
    let branch = nominal.max(72.5);
    let mut p = Thermal::new(&ctx, branch, gravity, radius);
    let h = mix(25, 2) * (1.0 + mix(25, 1) * ctx.l10 * (0.0172142 * (day - TEMPERATURE[13])).cos());
    let n2 = species(&ctx, &p, z, branch, 2, h);
    let mut d = [0.; 7];
    d[2] = n2.density;
    for i in [0, 1, 3, 4, 5, 6] {
        let gas = species(&ctx, &p, z, branch, i, 1.0);
        d[i] = correction(i, z, gas.bound, n2.bound.unwrap(), ctx.dfa) * gas.density;
    }
    let (gas, hot) = if nominal >= 72.5 {
        (
            4.0 * d[0] + 16.0 * d[1] + 28.0 * d[2] + 32.0 * d[3] + 40.0 * d[4] + d[5] + 14.0 * d[6],
            anomalous(&ctx, &mut p, z),
        )
    } else {
        (lower_density(&ctx, &p, alt, nominal, &n2, &d), 0.0)
    };
    1.66e-21 * (gas + 16.0 * hot)
}
rustler::init!("Elixir.Orbital.Astro.Environment.NRLMSISE00.Native");
