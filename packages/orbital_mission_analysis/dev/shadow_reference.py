"""Independent ray intersections. Generate from this package with
uv run --with numpy python dev/shadow_reference.py [--full] > output.json
"""
import json
import sys

import numpy as np

SEED = 8191
M = 96
rng = np.random.default_rng(SEED)
# Four independent active cells in the unit square.
x, y = np.meshgrid((np.arange(2*M)+0.5)/(2*M), (np.arange(2*M)+0.5)/(2*M))


def box(s, center, size):
    a, b, c = center
    u, v, w = size
    near = np.zeros_like(x)
    far = np.full_like(x, np.inf)
    for p, d, origin, length in zip((x, y, 0), s, (a, b, c), (u, v, w)):
        t = (origin-p)/d
        near = np.maximum(near, t-abs(length/d)/2)
        far = np.minimum(far, t+abs(length/d)/2)
    return far > near


def plate(s, origin, u, v):
    normal = np.cross(u, v)
    a, b, c = origin
    t = ((a-x)*normal[0]+(b-y)*normal[1]+c*normal[2]) / (normal @ s)
    hit = t > 0
    for axis in (u, v):
        coord = (x-a)*axis[0]+(y-b)*axis[1]-c*axis[2]+t*(axis @ s)
        hit &= (coord >= 0) & (coord <= 1)
    return hit


def cylinder(s):
    # Finite vertical circular cylinder, including both caps.
    a = s[0]**2+s[1]**2
    b = (x-.42)*s[0]+(y-.39)*s[1]
    c = (x-.42)**2+(y-.39)**2-.115**2
    disc = b*b-a*c
    root = np.sqrt(np.maximum(0, disc))
    return (disc >= 0) & ((-b+root)/a >= .1/s[2]) & ((-b-root)/a <= .6/s[2])


def wing(s, angles):
    # Right-handed rotations about a displaced Y hinge and an inner X hinge.
    alpha, beta = np.deg2rad(angles+[0])[:2]
    ca, sa = np.cos(alpha), np.sin(alpha)
    cb, sb = np.cos(beta), np.sin(beta)
    outer = np.array([[ca, 0, sa], [0, 1, 0], [-sa, 0, ca]])
    inner = np.array([[1, 0, 0], [0, cb, -sb], [0, sb, cb]])
    p, q = np.array([.2, 0, 1]), np.array([0, .4, 1])
    origin = p + outer @ (q-p+inner @ ([0, 0, 1]-q))
    u, v, _ = (outer @ inner).T
    return plate(s, origin, u, v)


def rows():
    for i in range(10000):
        kind = i % 8
        z = rng.uniform(.08, 1)
        phi = rng.uniform(-np.pi, np.pi)
        s = np.array([np.cos(phi)*np.sqrt(1-z*z), np.sin(phi)*np.sqrt(1-z*z), z])
        angles = rng.uniform(-45, 45, 1+(kind == 6)).tolist() if kind in (5, 6) else []
        if '--full' not in sys.argv and i >= 96:
            break
        if kind in (0, 1):
            hit = box(s, [1.1, .5, .4 if kind == 0 else 0], [.4, .6, .5])
        elif kind in (2, 4, 7):
            hit = plate(s, [0, 0, 0 if kind == 7 else .5], np.eye(3)[0], np.eye(3)[1])
            if kind == 4:
                hit |= box(s, [.4, .35, .2], [.4, .6, .3])
        elif kind == 3:
            hit = cylinder(s)
        else:
            hit = wing(s, angles)
        yield [kind, s.tolist(), angles, (1-hit.reshape(2,M,2,M).mean(axis=(1,3))).flatten().tolist()]


print(json.dumps(dict(seed=SEED, grid=M, rows=list(rows())), separators=(',', ':')))
