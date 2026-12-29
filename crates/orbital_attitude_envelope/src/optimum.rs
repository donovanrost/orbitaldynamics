use super::{finite, min_first, Binding, Failure, Limits, Motor};
use orbital_attitude_agility::envelope::{acceleration, Line};

#[derive(Clone, Copy)]
pub(super) struct Edge {
    beta: f64,
    alpha: f64,
    binding: Binding,
    start: f64,
}

impl Edge {
    fn label<'a>(&self, motors: &[Motor<'a>]) -> &'a str {
        match self.binding {
            Binding::Motor(i) => motors[i].label,
            _ => "declared_accel_cap",
        }
    }
}

// Increasing slope magnitude, retaining only intersections on the lower
// envelope. Equal slopes keep the smallest intercept, then the first label.
fn hull(edges: &mut Vec<Edge>, motors: &[Motor]) -> Result<(), Failure> {
    edges.sort_unstable_by(|a, b| {
        a.beta
            .partial_cmp(&b.beta)
            .unwrap()
            .then_with(|| a.alpha.partial_cmp(&b.alpha).unwrap())
            .then_with(|| a.label(motors).cmp(b.label(motors)))
            .then_with(|| a.binding.cmp(&b.binding))
    });
    let mut len = 0;
    'next: for i in 0..edges.len() {
        let mut edge = edges[i];
        while len > 0 {
            let last = edges[len - 1];
            if last.beta == edge.beta {
                continue 'next;
            }
            let x = finite((edge.alpha - last.alpha) / (edge.beta - last.beta))?;
            if x > last.start {
                edge.start = x;
                break;
            }
            len -= 1;
        }
        edges[len] = edge;
        len += 1;
    }
    edges.truncate(len);
    Ok(())
}

pub(super) fn optimum(
    lines: &[Line],
    motors: &[Motor],
    edges: &mut Vec<Edge>,
    angle: f64,
    (mut limit, mut binding): (f64, Binding),
    accel: f64,
) -> Result<Limits, Failure> {
    for (i, l) in lines.iter().enumerate() {
        if l.inertia == 0. && finite(l.gyro * limit)? > l.available && l.gyro > 0. {
            limit = finite(l.available / l.gyro)?;
            binding = Binding::Motor(i);
        }
    }
    if limit <= 0. {
        return Err(Failure::Envelope);
    }
    let (a0, _) = acceleration(lines, 0., accel)?;
    if a0 <= 0. {
        return Err(Failure::Envelope);
    }
    edges.clear();
    edges.push(Edge {
        beta: 0.,
        alpha: accel,
        binding: Binding::DeclaredAccel,
        start: 0.,
    });
    for (i, l) in lines.iter().enumerate() {
        if l.inertia > 0. && finite(l.inertia * a0 + l.gyro * limit)? >= l.available {
            edges.push(Edge {
                beta: finite(l.gyro / l.inertia)?,
                alpha: finite(l.available / l.inertia)?,
                binding: Binding::Motor(i),
                start: 0.,
            });
        }
    }
    hull(edges, motors)?;
    let root = finite(angle.sqrt())?;
    let mut best = None;
    let mut time = f64::INFINITY;
    let mut visit = |speed, rate_binding| -> Result<(), Failure> {
        if speed > 0. && speed <= limit {
            let (a, ab) = acceleration(lines, speed, accel)?;
            if a > 0. {
                let peak = min_first(speed, finite(angle * a)?.sqrt());
                let t = finite(angle / peak + peak / a)?;
                if t < time {
                    time = t;
                    best = Some(Limits {
                        rate: speed,
                        accel: a,
                        rate_binding,
                        accel_binding: Binding::motor(ab),
                    });
                }
            }
        }
        Ok(())
    };
    // Visit the corner, triangular boundary and stationary point of each
    // piece in this order. Recheck every line even at a rounded intersection.
    for &Edge {
        beta,
        alpha,
        binding,
        start,
    } in edges.iter()
    {
        if alpha > 0. && start <= limit {
            let d = finite(beta * root)?;
            let triangle = finite(2. * root * alpha / finite((d * d + 4. * alpha).sqrt() + d)?)?;
            let stationary = finite(root * alpha / finite(alpha.sqrt() + d)?)?;
            visit(start, binding)?;
            visit(triangle, binding)?;
            visit(stationary, binding)?;
        }
    }
    visit(limit, binding)?;
    best.ok_or(Failure::Envelope)
}
