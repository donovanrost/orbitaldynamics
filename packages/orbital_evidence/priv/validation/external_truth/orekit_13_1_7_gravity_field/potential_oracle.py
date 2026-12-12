"""Differentiate a sparse scalar potential by centered differences in 70-digit arithmetic."""
from decimal import Decimal as D, getcontext
from math import factorial
from pathlib import Path

getcontext().prec = 70
R, MU, H = D('6378.1363'), D('398600.4415'), D('1e-10')
# Isolate the highest supported degree so a monopole cannot hide its errors.
TERMS = [(360, m, D(m+1)*D('1e-9'), D(-m)*D('1e-10')) for m in (0, 1, 2, 360)]


def angular(n, m, t):
    # m-th derivative of the ordinary Legendre polynomial, evaluated by
    # differentiating its generating function (Gegenbauer recurrence).
    a = D(factorial(2*m)) / (2**m * factorial(m))
    b = D(0)
    for k in range(1, n-m+1):
        a, b = ((2*k+2*m-1)*t*a - (k+2*m-1)*b)/k, a
    return a * (D((2*n+1)*(1 if m == 0 else 2))*factorial(n-m)/factorial(n+m)).sqrt()


def potential(x, y, z):
    r = (x*x+y*y+z*z).sqrt()
    result = D(0)
    for n, m, c, s in TERMS:
        re, im = D(1), D(0)
        for _ in range(m):
            re, im = (re*x-im*y)/r, (re*y+im*x)/r
        result += (R/r)**n * angular(n,m,z/r) * (re*c+im*s)
    return MU/r*result


def derivatives(point):
    def shifted(*steps):
        p = list(point)
        for i, delta in steps:
            p[i] += delta
        return potential(*p)
    center = shifted()
    gradient = [(shifted((i,H))-shifted((i,-H)))/(2*H) for i in range(3)]
    def hessian(i,j):
        if i == j:
            return (shifted((i,H))+shifted((i,-H))-2*center)/(H*H)
        return (shifted((i,H),(j,H))+shifted((i,-H),(j,-H))
                -shifted((i,H),(j,-H))-shifted((i,-H),(j,H)))/(4*H*H)
    return [*gradient, *(hessian(i,j) for i in range(3) for j in range(3))]


with Path(__file__).with_name('oracle.csv').open('w') as out:
    for p in [(6380,0,0),(0,0,6380),(0,0,-6380),(4500,300,4500)]:
        point = tuple(map(D,p))
        print(*point,*(float(v) for v in derivatives(point)),sep=',',file=out)
