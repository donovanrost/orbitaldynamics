"""Regenerate budget.csv with Python 3. Linear Friis power and Jones vectors.

Free-space propagation per ITU-R P.525 and noise per NASA ACTS link budget
appendix (NTRS 19890010985). The ground site is at the WGS 84 equator.
"""
import csv
import math as m
from pathlib import Path

# Major axes perpendicular, signed minor axes in quadrature.
wave = (1, 0.7j)
matched = (-0.8j, 1)
overlap = sum(a * b.conjugate() for a, b in zip(wave, matched))
coupling = abs(overlap)**2 / (1 + 0.7**2) / (1 + 0.8**2)
exponent = m.log(0.5) / m.log(m.cos(m.radians(40)))
radius = 6378.137
with Path(__file__).with_suffix('.csv').open('w', newline='') as f:
    out = csv.writer(f, lineterminator='\n')
    out.writerow(['x_km', 'y_km', 'receive_db_hz', 'transmit_db_hz', 'closure_db_hz'])
    for elevation in range(10, 91, 4):
        e = m.radians(elevation)
        r = m.sqrt((radius + 600)**2 - (radius*m.cos(e))**2) - radius*m.sin(e)
        x, y = radius + r*m.sin(e), r*m.cos(e)
        angle = m.atan2(radius*m.cos(e), radius*m.sin(e) + r)
        residual = max(0, angle - m.radians(25))
        gain = max(0.01, 10**0.6 * m.cos(residual)**exponent)
        atm = 4 - elevation/10 if elevation < 30 else 1 - (elevation-30)/120
        def cn0(freq, power_gain_over_temp):
            transfer = (299792458 / freq / (4*m.pi*r*1000))**2
            carrier = power_gain_over_temp * transfer * coupling / 10**((atm+1)/10)
            return 10*m.log10(carrier/1.380649e-23)
        out.writerow([x, y, cn0(2.05e9, 10**1.1 * gain / 450),
                      cn0(2.25e9, 5 * gain * 10**(-1.7)), 10*m.log10(250000 * 10**0.6)])
