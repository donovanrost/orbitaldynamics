//! Ordered differential Newtonian gravity. GM in km³/s², acceleration in km/s².
use crate::{finite, Error, Source, Stage, StagePlan, Tdb, V};
use orbital_trajectory::dot;

pub struct Kernel {
    gm: f64,
}

impl Kernel {
    pub fn new(gm: f64) -> Result<Self, Error> {
        if !gm.is_finite() || gm <= 0. {
            return Err(Error::InvalidBody);
        }
        Ok(Self { gm })
    }
    fn field(&self, s: V, r: V) -> Result<(V, f64, f64), Error> {
        let d: V = std::array::from_fn(|i| s[i] - r[i]);
        let d2 = dot(d, d);
        let s2 = dot(s, s);
        if !d2.is_finite() || !s2.is_finite() {
            return Err(Error::NonFinite);
        }
        if d2 == 0. {
            return Err(Error::Encounter);
        }
        if s2 == 0. {
            return Err(Error::ZeroRange);
        }
        let d3 = d2 * d2.sqrt();
        let s3 = s2 * s2.sqrt();
        let k = self.gm / d3;
        if !d3.is_finite() || !s3.is_finite() || !k.is_finite() || s3 == 0. {
            return Err(Error::NonFinite);
        }
        let a = if d2 < 0.25 * s2 || d2 > 4. * s2 {
            let h = self.gm / s3;
            std::array::from_fn(|i| k * d[i] - h * s[i])
        } else {
            // Rationalize the difference of inverse cubes (Battin).
            // Preserve the scalar evaluator's parentheses at both thresholds.
            let q = dot(r, std::array::from_fn(|i| r[i] - 2. * s[i])) / s2;
            let denominator = 1. + d3 / s3;
            if !denominator.is_finite() {
                return Err(Error::NonFinite);
            }
            let f = q * (3. + q * (3. + q)) / denominator;
            std::array::from_fn(|i| -k * (r[i] + f * s[i]))
        };
        Ok((finite(a)?, k, d2))
    }

    pub fn evaluate(&self, s: V, r: V) -> Result<V, Error> {
        Ok(self.field(s, r)?.0)
    }
    /// Row-major derivative with respect to spacecraft position, in s⁻².
    pub fn gradient(&self, s: V, r: V) -> Result<[V; 3], Error> {
        let (_, k, d2) = self.field(s, r)?;
        let [x, y, z]: V = std::array::from_fn(|i| s[i] - r[i]);
        let c = 3. * k / d2;
        let (xy, xz, yz) = (c * x * y, c * x * z, c * y * z);
        Ok([
            finite([c * x * x - k, xy, xz])?,
            finite([xy, c * y * y - k, yz])?,
            finite([xz, yz, c * z * z - k])?,
        ])
    }
}

pub struct Body<'a> {
    pub source: &'a Source,
    pub gm: f64,
    pub gm_source: &'a str,
}

pub struct ThirdBody<'a> {
    bodies: Vec<(Body<'a>, Kernel)>,
}

impl<'a> ThirdBody<'a> {
    pub fn new(bodies: Vec<Body<'a>>) -> Result<Self, Error> {
        if bodies.is_empty() {
            return Err(Error::InvalidBody);
        }
        let mut seen = std::collections::HashSet::new();
        let mut prepared = Vec::with_capacity(bodies.len());
        for body in bodies {
            body.source.geocentric()?;
            let target = body.source.metadata().target;
            if target == 399 || !seen.insert(target) || body.gm_source.trim().is_empty() {
                return Err(Error::InvalidBody);
            }
            let kernel = Kernel::new(body.gm)?;
            prepared.push((body, kernel));
        }
        Ok(Self { bodies: prepared })
    }
    pub fn bodies(&self) -> impl Iterator<Item = &Body<'a>> {
        self.bodies.iter().map(|(b, _)| b)
    }
    fn sum(
        &self,
        r: V,
        mut position: impl FnMut(usize, &Source) -> Result<V, Error>,
    ) -> Result<V, Error> {
        let mut a = [0.; 3];
        for (i, (body, kernel)) in self.bodies.iter().enumerate() {
            let value = kernel.evaluate(position(i, body.source)?, r)?;
            a = finite(std::array::from_fn(|j| a[j] + value[j]))?;
        }
        Ok(a)
    }
    pub fn acceleration(&self, at: Tdb, r: V) -> Result<V, Error> {
        self.sum(r, |_, source| source.position(at))
    }
    pub fn bind<'p>(&'p self, plan: &'p StagePlan<'p>) -> Result<Bound<'p>, Error> {
        let slots = self
            .bodies()
            .map(|b| plan.slot(b.source)?.ok_or(Error::InvalidPlan))
            .collect::<Result<_, _>>()?;
        Ok(Bound {
            model: self,
            plan,
            slots,
        })
    }
}

pub struct Bound<'a> {
    model: &'a ThirdBody<'a>,
    plan: &'a StagePlan<'a>,
    slots: Vec<usize>,
}
impl Bound<'_> {
    pub fn acceleration(&self, stage: &Stage<'_>, r: V) -> Result<V, Error> {
        if !std::ptr::eq(self.plan, stage.plan) {
            return Err(Error::InvalidPlan);
        }
        self.model.sum(r, |i, _| Ok(stage.values[self.slots[i]]))
    }
}
