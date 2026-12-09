"""Generate WGS-84 terrestrial reference cases with PyERFA 2.0.1.5."""
import csv
import sys
import erfa
import math

rows = csv.writer(sys.stdout, lineterminator="\n")
rows.writerow("lat lon height_km x_km y_km z_km erfa_lat".split())
for lat in [-90, -89.999999, -78, -54, -45, 0, 45, 54, 78, 89.999999, 90]:
    for i, height in enumerate([-5, 0, 500, 20000, 35786, 50000]):
        lon = [-180, -179.999999, -73.25, 0, 179.999999, 180][i]
        xyz = erfa.gd2gc(1, math.radians(lon), math.radians(lat), height * 1000)
        _, phi, _ = erfa.gc2gd(1, xyz)
        rows.writerow([lat, lon, height, *(xyz / 1000), math.degrees(phi)])
