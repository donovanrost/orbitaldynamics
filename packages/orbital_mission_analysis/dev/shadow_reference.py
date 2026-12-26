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


def box(s, center, size, points=(x, y, 0)):
    a, b, c = center
    u, v, w = size
    near = np.zeros_like(x)
    far = np.full_like(x, np.inf)
    for p, d, origin, length in zip(points, s, (a, b, c), (u, v, w)):
        t = (origin-p)/d
        near = np.maximum(near, t-abs(length/d)/2)
        far = np.minimum(far, t+abs(length/d)/2)
    return far > near


def plate(s, origin, u, v, points=(x, y, 0)):
    px, py, pz = points
    normal = np.cross(u, v)
    a, b, c = origin
    t = ((a-px)*normal[0]+(b-py)*normal[1]+(c-pz)*normal[2]) / (normal @ s)
    hit = t > 0
    for axis in (u, v):
        coord = (px-a)*axis[0]+(py-b)*axis[1]+(pz-c)*axis[2]+t*(axis @ s)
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


def wing(angles, height):
    # Right-handed rotations about a displaced Y hinge and an inner X hinge.
    alpha, beta = np.deg2rad(angles+[0])[:2]
    ca, sa = np.cos(alpha), np.sin(alpha)
    cb, sb = np.cos(beta), np.sin(beta)
    outer = np.array([[ca, 0, sa], [0, 1, 0], [-sa, 0, ca]])
    inner = np.array([[1, 0, 0], [0, cb, -sb], [0, sb, cb]])
    p, q = np.array([.2, 0, 1]), np.array([0, .4, 1])
    origin = p + outer @ (q-p+inner @ ([0, 0, height]-q))
    return origin, outer @ inner


def rows():
    for i in range(10000):
        kind = i % 12
        z = rng.uniform(.08, 1)
        phi = rng.uniform(-np.pi, np.pi)
        s = np.array([np.cos(phi)*np.sqrt(1-z*z), np.sin(phi)*np.sqrt(1-z*z), z])
        angles = rng.uniform(-45, 45, 1+(kind in (6, 9, 11))).tolist() if kind in (5, 6, 8, 9, 10, 11) else []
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
        elif kind in (5, 6):
            origin, rotation = wing(angles, 1)
            hit = plate(s, origin, *rotation.T[:2])
        else:
            origin, rotation = wing(angles, 0)
            u, v, normal = rotation.T
            points = [a + x*b + y*c for a, b, c in zip(origin, u, v)]
            s = rotation @ s
            if kind in (8, 9):
                hit = box(s, [.55, .5, .5], [.4, .6, .5], points)
            else:
                hit = plate(s, origin + .5*normal, u, v, points)
        yield [kind, s.tolist(), angles, (1-hit.reshape(2,M,2,M).mean(axis=(1,3))).flatten().tolist()]


print(json.dumps(dict(seed=SEED, grid=M, rows=list(rows())), separators=(',', ':')))
