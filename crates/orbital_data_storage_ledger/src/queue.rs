use super::{Error, Float, Integer, N, Quantity, Range, State, ZERO};
use std::collections::{BTreeMap, VecDeque};

pub(super) struct Lot {
    pub volume: N,
    pub first: Option<N>,
    pub last: Option<N>,
    pub weights: Vec<(Option<usize>, N)>,
}
#[derive(Default)]
pub(super) struct Queue {
    pub lots: VecDeque<Lot>,
    pub total: N,
}

fn tolerance(value: N) -> N {
    Float(1.0e-9 * value.real().max(1.))
}
impl Queue {
    // Recorder arithmetic and sequential FIFO debits round independently.
    // Reconcile only at a physical boundary and only within the ledger tolerance.
    pub fn reconcile(&mut self, fill: N, capacity: N) -> Result<(), Error> {
        if fill == ZERO {
            let residual = self.lots.iter().try_fold(ZERO, |v, l| v.add(l.volume))?;
            if residual > tolerance(capacity) {
                return Err(Error::EmptyMismatch);
            }
            self.lots.clear();
            self.total = Float(0.);
        } else if fill == capacity {
            let mut delta = capacity.sub(self.total)?;
            let limit = tolerance(capacity);
            if delta > limit || delta < limit.neg()? {
                return Err(Error::CapacityMismatch);
            }
            while delta != ZERO {
                let tail = self.lots.back_mut().ok_or(Error::CapacityMismatch)?;
                let adjusted = tail.volume.add(delta)?;
                if adjusted > ZERO {
                    tail.volume = adjusted;
                    break;
                }
                self.lots.pop_back();
                delta = adjusted;
            }
            self.total = capacity;
        }
        Ok(())
    }
}

fn credit<K: Ord>(map: &mut BTreeMap<K, N>, key: K, mass: N) -> Result<(), Error> {
    use std::collections::btree_map::Entry;
    match map.entry(key) {
        Entry::Vacant(e) => {
            e.insert(mass);
        }
        Entry::Occupied(mut e) => {
            let next = e.get().add(mass)?;
            e.insert(next);
        }
    }
    Ok(())
}

impl State<'_> {
    pub(super) fn consume(
        &mut self,
        mut demand: N,
        mut a: N,
        b: N,
        id: usize,
    ) -> Result<(), Error> {
        let r = &mut self.report;
        let contact = r.contacts.get_mut(&id).ok_or(Error::InvalidInput)?;
        loop {
            let Some(lot) = self.queue.lots.front_mut() else {
                return if demand <= tolerance(r.peak) {
                    Ok(())
                } else {
                    Err(Error::DeliveryExceedsInventory)
                };
            };
            let taken = lot.volume.min(demand);
            let at = if demand == taken {
                b
            } else {
                a.add(b.sub(a)?.mul(taken.div(demand)?)?)?
            };
            if let Some(first) = lot.first {
                let last = lot.last.ok_or(Error::InvalidInput)?;
                let generated = if lot.volume == taken {
                    last
                } else {
                    first.add(last.sub(first)?.mul(taken.div(lot.volume)?)?)?
                };
                self.ranges.push(Range::new(
                    ZERO.max(a.sub(first)?),
                    ZERO.max(at.sub(generated)?),
                    taken,
                ));
                lot.first = Some(generated);
            } else {
                r.censored = r.censored.add(taken)?;
                let midpoint = a.add(at.sub(a)?.div(Integer(2))?)?;
                r.censored_age_bit_s = r.censored_age_bit_s.add(taken.mul(midpoint)?)?;
            }
            self.queue.total = self.queue.total.sub(taken)?;
            for &(source, share) in &lot.weights {
                let mass = taken.mul(share)?;
                contact.delivered = contact.delivered.add(mass)?;
                credit(&mut contact.by_source, source, mass)?;
                if let Some(index) = source {
                    let s = r.sources.get_mut(&index).ok_or(Error::InvalidInput)?;
                    s.last_delivery = Some(self.asset.start.add(at)?);
                    s.delivered = s.delivered.add(mass)?;
                    credit(&mut s.by_contact, id, mass)?;
                }
            }
            if taken == lot.volume {
                self.queue.lots.pop_front();
            } else {
                lot.volume = lot.volume.sub(taken)?;
            }
            if demand <= taken {
                return Ok(());
            }
            demand = demand.sub(taken)?;
            a = at;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Asset, Contact, Report};

    #[test]
    fn reject_residuals_beyond_tolerance() {
        let mut q = Queue::default();
        assert_eq!(
            q.reconcile(Integer(2), Integer(2)),
            Err(Error::CapacityMismatch)
        );
        q.lots.push_back(Lot {
            volume: Integer(1),
            first: None,
            last: None,
            weights: vec![],
        });
        assert_eq!(q.reconcile(ZERO, Integer(2)), Err(Error::EmptyMismatch));
        let asset = Asset {
            start: ZERO,
            stop: Integer(1),
            capacity: Integer(2),
            max_write: None,
            max_read: None,
            initial: vec![],
            contacts: 1,
            rows: vec![],
            order: None,
        };
        let mut state = State {
            asset: &asset,
            stored: ZERO,
            queue: Queue::default(),
            report: Report::default(),
            ranges: &mut vec![],
        };
        state.report.contacts.insert(0, Contact::default());
        assert_eq!(
            state.consume(Integer(1), ZERO, Integer(1), 0),
            Err(Error::DeliveryExceedsInventory)
        );
        assert!(state.consume(Float(1e-10), ZERO, Integer(1), 0).is_ok());
    }
}
