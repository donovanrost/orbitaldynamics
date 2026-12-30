use crate::{Error, Source, Tdb, V};

/// Unique sources in first-request order. Use only when stage setup is
/// shared. Unshared forces must interleave each query with its kernel.
pub struct StagePlan<'a> {
    sources: Vec<&'a Source>,
}

/// A successfully filled view. Its borrow prevents scratch reuse until
/// all consumers have finished with this instant.
pub struct Stage<'a> {
    pub(crate) plan: &'a StagePlan<'a>,
    pub(crate) values: &'a [V],
    at: Tdb,
}

impl<'a> StagePlan<'a> {
    pub fn new(requests: impl IntoIterator<Item = &'a Source>) -> Result<Self, Error> {
        let mut plan = Self {
            sources: Vec::new(),
        };
        for s in requests {
            s.geocentric()?;
            if plan.slot(s)?.is_none() {
                plan.sources.push(s);
            }
        }
        Ok(plan)
    }
    pub(crate) fn slot(&self, s: &Source) -> Result<Option<usize>, Error> {
        let m = s.metadata();
        let slot = self.sources.iter().position(|p| {
            let a = p.metadata();
            a.target == m.target
                && a.observer == m.observer
                && a.axes == m.axes
                && a.identity == m.identity
        });
        if let Some(i) = slot {
            let existing = self.sources[i];
            if !std::ptr::eq(existing, s) && existing != s {
                return Err(Error::InvalidPlan);
            }
        }
        Ok(slot)
    }
    /// Bind once, including when the pressure and gravity handles are
    /// separately decoded copies of the same prepared Sun.
    pub fn bind_sun(&self, source: &Source) -> Result<BoundSun<'_>, Error> {
        source.sun()?;
        let slot = self.slot(source)?.ok_or(Error::InvalidPlan)?;
        Ok(BoundSun { plan: self, slot })
    }
    pub fn slots(&self) -> usize {
        self.sources.len()
    }
    pub fn evaluate<'s>(&'s self, at: Tdb, scratch: &'s mut [V]) -> Result<Stage<'s>, Error> {
        let values = scratch.get_mut(..self.slots()).ok_or(Error::InvalidPlan)?;
        for (out, s) in values.iter_mut().zip(&self.sources) {
            *out = s.position(at)?;
        }
        Ok(Stage {
            plan: self,
            values,
            at,
        })
    }
}
impl Stage<'_> {
    pub fn time(&self) -> Tdb {
        self.at
    }
}

pub struct BoundSun<'a> {
    plan: &'a StagePlan<'a>,
    slot: usize,
}
impl BoundSun<'_> {
    pub fn position(&self, stage: &Stage<'_>) -> Result<V, Error> {
        if !std::ptr::eq(self.plan, stage.plan) {
            return Err(Error::InvalidPlan);
        }
        Ok(stage.values[self.slot])
    }
}
