use orbital_attitude_control::*;

// Same order as the captured inbox, followed by optional envelope evidence
// for the ground cases. Compare IEEE words, including both signs of zero.
pub fn outputs(held: Held, obs: Option<Observation>, mut emit: impl FnMut(u64)) {
    for &v in held
        .command_nm
        .0
        .iter()
        .chain(held.predicted_reaction_nm.0.iter())
        .chain(held.requested_nm.iter())
        .chain(held.limited_nm.iter())
    {
        emit(v.to_bits())
    }
    for c in held.clips {
        emit(c.rating as u64 | (c.envelope as u64) << 1 | (c.momentum as u64) << 2);
    }
    emit(obs.is_some() as u64);
    if let Some(o) = obs {
        emit(match o.status {
            Status::Terminal => 0,
            Status::Commanded { hold_s } => hold_s.to_bits(),
        });
        if let Some(t) = o.tracking {
            emit(t.negated as u64);
            emit(t.half_turn as u64);
            emit(t.abs_scalar.to_bits());
            for v in [o.stored_nms.0, t.vector.0, t.delta_rate.0]
                .into_iter()
                .flatten()
            {
                emit(v.to_bits())
            }
        } else {
            for v in o.stored_nms.0 {
                emit(v.to_bits())
            }
        }
    }
    if let Some(trace) = held.trace {
        for e in trace {
            emit(e.is_some() as u64);
            if let Some(e) = e {
                emit(e.reach_rad_s.to_bits());
                emit(e.bound_nm.to_bits());
            }
        }
    }
}
