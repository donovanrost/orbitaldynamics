"""Gaussian Kolmogorov screen, Goodman & Narayan (2006), Eqs. 7–10 at eta=0."""

import ast
from pathlib import Path

import numpy as np
from numpy.polynomial.legendre import leggauss
from scipy.interpolate import CubicSpline
from scipy.special import gamma, j1

alpha = 5 / 3
C = -(2 ** (1 + alpha)) * gamma(1 + alpha / 2) / gamma(-alpha / 2)
weak = C * np.pi / (4 * gamma(1 + alpha / 2) * np.sin(np.pi * alpha / 4))


def pupil(x, e):
    return (2 * (j1(x) - e * j1(e * x)) / (x * (1 - e**2))) ** 2


def quadrature(n=6, extent=80, angles=64, scale=1):
    # t=q*s. Integrate the constant and linear terms in phase covariance
    # analytically. Smoothly truncate the oscillatory residual at large t.
    u, w = leggauss(n)
    edges = np.r_[0, np.geomspace(1e-6, 1, 13), np.arange(3, extent * 1.6 + 2, 2)]
    mid = (edges[1:] + edges[:-1]) / 2
    half = np.diff(edges) / 2
    t = (mid[:, None] + half[:, None] * u).reshape(-1, 1)
    ang = np.cos(np.pi * (np.arange(angles) + 0.5) / (2 * angles))
    wt = (half[:, None] * w).reshape(-1, 1) * t * np.exp(-((t / extent) ** 8)) / angles
    W = (wt * np.cos(t * ang)).ravel()
    # Log q grid, resolving Fresnel oscillations in the transition.
    q = np.r_[
        np.geomspace(0.0001, 4, 480 * scale, endpoint=False),
        np.sqrt(np.linspace(16, 144, 256 * scale, endpoint=False)),
        np.geomspace(12, 65536, 560 * scale),
    ]
    return q, t, ang, W


def fresnel(q):
    # Average the unresolved rapid fringes, matching the weak layer filter.
    x = np.clip((q * q - 96) / 48, 0, 1)
    return (1 - x * x * (3 - 2 * x)) * np.cos(q * q)


def spectrum(R, **opts):
    """Return dimensionless q and contributions per d ln q, by R.

    U is the phase structure function at sqrt(z/k). Normalize by the
    analytic weak integral to avoid a mismatch from rounded constants.
    """
    q, t, ang, W = quadrature(**opts)
    U = np.atleast_1d(R) / weak
    rows = []
    for k in q:
        b = k**alpha
        s = t / k
        p = s * s + k * k
        h = 2 * t * ang
        cov = (((p + h) ** (alpha / 2) + (p - h) ** (alpha / 2)) / 2 - s**alpha).ravel()
        # D(q) - covariance of the Gaussian phase differences.
        loss = b - cov
        if k > 100:
            # Avoid cancellation near the origin at high spatial frequency.
            loss = (
                s**alpha
                - alpha / 2 * k ** (alpha - 2) * s * s * (1 + (alpha - 2) * ang**2)
            ).ravel()
            cov = b - loss
        linear = C / b * (1 - fresnel(k))
        attenuation = np.exp(-U * b)
        rem = np.exp(-U[:, None] * loss) @ W - attenuation * (W.sum() + U * (cov @ W))
        # The subtracted term carries the same cusp at s=q. Restore the
        # oscillatory part of the residual suppressed by the radial taper.
        # At the cusp the exponential multiplier of the leading
        # nonanalytic term is exp[-U (2 - 2^(alpha-1)) q^alpha].
        if k <= 12:
            rem -= (
                C
                / b
                * U
                * fresnel(k)
                * (1 - np.exp(-((k * k / opts.get("extent", 80)) ** 8)))
                * (np.exp(-(2 - 2 ** (alpha - 1)) * b * U) - attenuation)
            )
        rows.append((linear * attenuation * U, rem))
    v1, rest = np.array(rows).transpose(1, 2, 0)
    return q, v1, rest


def integrate(q, v):
    return np.trapezoid(v, np.log(q), axis=-1)


def check(refine):
    R = np.array([0.1, 1.5, 4, 10, 20, 100, 1000])
    q, f, r = spectrum(
        R, **({"n": 8, "extent": 96, "angles": 88, "scale": 2} if refine else {})
    )
    w = C * q ** (-alpha) * (1 - fresnel(q)) / weak
    assert abs(integrate(q, w) - 1) < 1e-4
    filters = [
        pupil(q * d * np.sqrt(2 * np.pi / 1.55e-6 / (4 * 1140.23656)), e)
        for d in [0.05, 0.2, 0.4]
        for e in [0, 0.3]
    ]
    for strength, v in zip(R, f + r):
        print(
            strength,
            integrate(q, v),
            1 + 0.476 * (strength / weak) ** (-0.4),
            *(integrate(q, v * mask) for mask in filters),
        )


def compare(table, profile):
    """Evaluate both SI laws on the slant geometry printed by downlink."""
    wavelength, data = Path(profile).read_text().strip().split(" ", 1)
    layers, pupils = map(ast.literal_eval, data.replace("] [", "]|[").split("|"))
    k = 2 * np.pi / float(wavelength)
    z, strength = np.array(layers).T
    r = 2.25 * k ** (7 / 6) * strength * z ** (5 / 6)
    R = r.sum()
    with np.load(table) as archive:
        q = archive["q"]
        grid = archive["R"]
        if not grid[0] <= R <= grid[-1]:
            raise ValueError("profile outside development table")
        total = CubicSpline(np.log(grid), archive["first"] + archive["rest"])(np.log(R))
    linear = C * q ** (-alpha) * (1 - fresnel(q)) / weak
    linear /= integrate(q, linear)
    large, small = 1 + 1.11 * R**1.2, 1 + 0.69 * R**1.2
    print("R", R)
    print("diameter obstruction extended_SI screen_mixture_SI")

    def evaluate(diameter, obstruction):
        x = q[None, :] * (diameter * np.sqrt(k / (4 * z)))[:, None]

        def average(scale):
            return (r / R) @ pupil(x * scale, obstruction) if diameter else 1.0

        filtered = 0.49 * average(large ** (-0.5)) / large ** (7 / 6) + 0.51 * average(
            small**0.5
        ) / small ** (5 / 6)
        print(
            diameter,
            obstruction,
            np.expm1(R * integrate(q, linear * filtered)),
            integrate(q, total * average(1)),
        )

    for diameter, obstruction in [(0.0, 0.0), *pupils]:
        evaluate(diameter, obstruction)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--compare",
        nargs=2,
        metavar=("TABLE", "PROFILE"),
        help="compare laws using an existing archive and example stderr",
    )
    mode.add_argument(
        "--refine",
        action="store_true",
        help="increase radial and angular orders and extent",
    )
    mode.add_argument("--table", help="save development spectra as a NumPy archive")
    args = parser.parse_args()
    if args.compare:
        compare(*args.compare)
    elif args.table:
        R = np.geomspace(0.01, 20, 81)
        q, first, rest = spectrum(R)
        np.savez(args.table, R=R, q=q, first=first, rest=rest)
    else:
        check(args.refine)
