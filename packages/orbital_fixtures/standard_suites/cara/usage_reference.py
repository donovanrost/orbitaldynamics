"""Offline independent Hall usage oracle. See test/fixtures/cara/README.md."""
import json
from collections import Counter

import numpy as np
import openpyxl
from numpy.linalg import norm, solve
from scipy.special import erfcinv

from variation_reference import dataset, hashes, mu, out, source, unit

tail = np.sqrt(2) * erfcinv(1e-16)


def plane(h, k):
    return np.array([[1-h*h+k*k, 2*h*k], [2*h*k, 1+h*h-k*k],
                     [-2*h, 2*k]]) / (1+h*h+k*k)


def ellipse(e):
    # Planar map from the eccentric longitude circle to the orbit ellipse.
    b = np.sqrt(1-e@e)
    return b*np.eye(2) + np.outer(e, e)/(1+b)


def elements(state):
    r, v = state[:3], state[3:]
    momentum = np.cross(r, v)
    w = unit(momentum)
    h, k = w[:2] * [1, -1] / (1+w[2])
    frame = plane(h, k)
    a = 1/(2/norm(r)-v@v/mu)
    e = frame.T @ (np.cross(v, momentum)/mu-unit(r))
    cosine, sine = solve(ellipse(e), frame.T@r/a+e)
    longitude = np.arctan2(sine, cosine) - e[0]*sine + e[1]*cosine
    return np.array([np.sqrt(mu/a**3), *e, h, k, longitude])


def cartesian(z, t):
    n, f, g, h, k, longitude = z
    mean = longitude+n*t
    angle = mean
    for _ in range(12):
        angle -= (angle-f*np.sin(angle)+g*np.cos(angle)-mean)/(1-f*np.cos(angle)-g*np.sin(angle))
    radial = np.array([np.cos(angle), np.sin(angle)])
    tangent = np.array([-radial[1], radial[0]])
    e = z[1:3]
    frame = (mu/n**2)**(1/3)*plane(h, k)
    return np.r_[frame@(ellipse(e)@radial-e), frame@ellipse(e)@tangent*n/(1-e@radial)]


def jacobian(z, t):
    steps = 1e-24*np.eye(6)
    return np.column_stack([cartesian(z+1j*d, t).imag/1e-24 for d in steps])


def distribution(x, cov):
    z = elements(x)
    return z, solve(jacobian(z, 0), np.linalg.cholesky(cov))


def local(obj, centre, t):
    mean, root = obj
    delta = mean-centre
    delta[-1] = np.arctan2(np.sin(delta[-1]), np.cos(delta[-1]))
    j = jacobian(centre, t)
    x = cartesian(centre, t)
    factor = j@root
    return x+j@delta, factor@factor.T, x[:3]


def overlap(pair, t, radius):
    centres = [z for z, _ in pair]
    last = None
    for step in range(100):
        states = [local(obj, z, t) for obj, z in zip(pair, centres)]
        precision = [np.linalg.inv(c[:3, :3]) for _, c, _ in states]
        spread = np.linalg.inv(sum(precision))
        (x, a, _), (y, b, _) = states
        point = x[:3]+spread@precision[1]@(y-x)[:3]
        if last is not None:
            if step > 35:
                point = (last+point)/2
            diff = point-last
            if diff@solve(spread+radius**2*np.eye(3), diff) <= (1e-6 if step > 35 else 1e-12):
                return y-x, (a+b)[:3, :3]
        last = point
        centres = []
        for (state, cov, origin), inv in zip(states, precision):
            beta = cov[3:, :3]@inv
            def conditional(r):
                return state[3:]+beta@(r-state[:3])
            def energy(r):
                return norm(conditional(r))**2/2-mu/norm(r)
            r = point
            for _ in range(32):
                if abs(energy(r)/energy(origin)-1) <= 0.1:
                    break
                r = (r+origin)/2
            else:
                raise ValueError("pop_failed")
            z = elements(np.r_[r, conditional(r)])
            z[-1] -= t*z[0]
            centres.append(z)
    raise ValueError("pop_failed")


def quadratic(samples):
    times = sorted(sorted(samples), key=lambda t: samples[t][0])
    for count in range(3, len(times)+1):
        t = np.array(times[:count])
        q = [samples[x][0] for x in t]
        mid, scale = (max(t)+min(t))/2, np.ptp(t)/2
        design = np.vander((t-mid)/scale, 3)
        coef, _, rank, _ = np.linalg.lstsq(design, q, rcond=1000*count*np.finfo(float).eps)
        if rank == 3:
            return mid, scale, coef, lambda x: np.polyval(coef, (x-mid)/scale)
    raise ValueError("singular_fit")


def parabola(samples):
    mid, scale, (a, b, _), curve = quadratic(samples)
    if a <= 0:
        raise ValueError("nonpositive_curvature")
    return mid-scale*b/(2*a), scale/np.sqrt(a), curve


def reference(objects, radius, stats):
    for _ in range(2):
        if all(unit(np.cross(x[:3], x[3:]))[2]+1 >= 1e-6 for x, _ in objects):
            break
        idx = [1, 2, 0, 4, 5, 3]
        objects = [(x[idx], c[np.ix_(idx, idx)]) for x, c in objects]
    pair = [distribution(*o) for o in objects]
    period = 2*np.pi/max(z[0] for z, _ in pair)

    def metric(c):
        w, u = np.linalg.eigh(c)
        w = np.maximum(w, (1e-4*radius)**2)
        return (u/w)@u.T, np.log(w).sum(), max(w)

    def sample(t):
        state, cov = overlap(pair, t, radius)
        inv, logdet, largest = metric(cov)
        r = state[:3]
        h = inv@r
        low = logdet+max(0, r@h+radius**2/largest-2*radius*norm(h))
        return r@h+logdet, norm(state[3:]), low

    (x, a), (y, b) = objects
    r, v = (y-x)[:3], (y-x)[3:]
    if norm(v) == 0:
        raise ValueError("zero_relative_speed")
    inv, logdet, _ = metric((a+b)[:3, :3])
    width = 1/np.sqrt(v@inv@v)
    centre = -(r@inv@v)*width**2
    at_min = r+v*centre
    q0 = at_min@inv@at_min+logdet
    samples = {t: sample(t) for t in [centre-width, centre, centre+width]}
    speed = samples[centre][1]
    t, sigma, curve = parabola(samples)
    refine = abs(t-centre) >= 2.5*min(width, sigma) or abs(curve(t)-q0) >= 1
    t = np.clip(t, centre-21*width, centre+21*width)
    level = 1
    while refine:
        if level == 20:
            raise ValueError("refinement_limit")
        level += 1
        best = min(samples, key=lambda x: samples[x][0])
        cut = sorted(q for q, _, _ in samples.values())[2]
        edge = np.clip(t, min(samples), max(samples))
        try:
            samples[t] = sample(t)
        except ValueError:
            if t == edge or len(samples) > 3:
                raise
            t = (t+edge)/2
            continue
        if samples[t][0] < cut:
            speed = samples[t][1]
            t, sigma, curve = parabola(samples)
            q = curve(t)
        elif edge != t:
            stats["bisected"] += 1
            t = (t+edge)/2
            q = quadratic(samples)[3](t)
        else:
            t, q = best, samples[best][0]
        refine = abs(t-best) >= 2.5*sigma or abs(q-samples[best][0]) >= 1
    q, _, lower = sample(t)
    factor = np.log(speed*sigma/(norm(v)*width))+(q0-q)/2
    return dict(reason="converged", level=level, extended=min(1, 2*tail*sigma/period),
                offset=min(1, (abs(t)+tail*sigma)/period), log_factor=factor,
                inaccurate=-np.expm1(-abs(factor)),
                proxy=min(1, radius**2*speed*sigma/2*np.exp(-lower/2)))


def main():
    book = source("DataFiles/PcTestCaseCDMs/CARA_PcMethod_Test_Conjunctions.xlsx")
    rows = openpyxl.load_workbook(book, read_only=True, data_only=True).active.values
    header = next(rows)
    codes = {r[header.index("Conjunction_ID")]: r[header.index("ViolationsPc2D")] for r in rows}
    refs = json.loads((out/"pc3d.json").read_text())["cases"]
    cases = {}
    for key, radius, objects, _ in dataset():
        if key.startswith("Spreadsheet"):
            objects = [(x, np.array(c)) for (x, _), c in zip(objects, refs[key]["covariances"])]
        stats = Counter()
        try:
            row = reference(objects, radius, stats)
        except np.linalg.LinAlgError:
            row = dict(reason="non_positive_definite")
        except ValueError as exc:
            row = dict(reason=str(exc))
        if key in codes:
            row["violations"] = codes[key]
        if stats["bisected"]:
            print("Non-decreasing extrapolation:", key, stats["bisected"])
        cases[key] = row
    print(Counter(row["reason"] for row in cases.values()))
    assert len(cases) == 84 and len(codes) == 53
    (out/"usage.json").write_text(json.dumps(dict(cases=cases, sources=hashes),
                                             allow_nan=False, indent=2, sort_keys=True)+"\n")


if __name__ == "__main__":
    main()
