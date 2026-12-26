"""Render the mission inputs for GMAT using only the Python standard library."""
from datetime import datetime
from math import sqrt
from pathlib import Path
import sys

output = Path(sys.argv[1])
case = dict(line.split("=") for line in Path("case.properties").read_text().splitlines())
epoch = datetime.fromisoformat(case["epoch_utc"])
mu = float(case["mu_m3_s2"])
radius = float(case["radius_m"])
c20 = -float(case["j2"]) / sqrt(5)
(output / "mission.cof").write_text(
    f"POTFIELD  2  0  1 {mu:.14e} {radius:.14e} 1.00000000000000e+00\n"
    f"RECOEF    2  0   {c20:.14e}\nEND\n"
)

with (output / "eop.dat").open("w") as eop:
    print("     (0h UTC)\n", file=eop)
    for row in Path("finals2000A.all").read_text().splitlines():
        # Bulletin B x, y (arcseconds), UT1-UTC (seconds), Bulletin A LOD (ms).
        x, y, ut1 = map(float, row[134:165].split())
        lod = float(row[79:86]) / 1000
        print(f"{2000+int(row[:2]):4}{int(row[2:4]):4}{int(row[4:6]):4}"
              f"{int(float(row[7:15])):7}{x:11.6f}{y:11.6f}{ut1:12.7f}{lod:12.7f}", file=eop)

step = int(case["sample_step_s"])
with (output / "mission.script").open("w") as script:
    print(f"""Earth.Mu = {mu/1e9};
Earth.EquatorialRadius = 6378.137;
Earth.Flattening = {1/298.257223563};
Earth.NutationUpdateInterval = 0;
Create Spacecraft Sat;
Sat.DateFormat = UTCGregorian;
Sat.Epoch = '{epoch:%d %b %Y %H:%M:%S}.000';
Sat.CoordinateSystem = EarthMJ2000Eq;
Sat.DisplayStateType = Keplerian;
Sat.SMA = {float(case['semi_major_axis_m'])/1000};
Sat.ECC = 0;
Sat.INC = {case['inclination_deg']};
Sat.RAAN = {case['raan_deg']};
Sat.AOP = 0;
Sat.TA = {case['argument_of_latitude_deg']};
Create GroundStation Site;
Site.StateType = Spherical;
Site.HorizonReference = Ellipsoid;
Site.Location1 = {case['target_latitude_deg']};
Site.Location2 = {case['target_longitude_deg']};
Site.Location3 = {float(case['target_altitude_m'])/1000};
Create CoordinateSystem LocalSEZ;
LocalSEZ.Origin = Site;
LocalSEZ.Axes = Topocentric;
Create ForceModel Field;
Field.PrimaryBodies = {{Earth}};
Field.GravityField.Earth.Degree = 2;
Field.GravityField.Earth.Order = 0;
Field.GravityField.Earth.PotentialFile = '/case/mission.cof';
Field.Drag = None;
Field.SRP = Off;
Field.RelativisticCorrection = Off;
Field.ErrorControl = None;
Create Propagator Arc;
Arc.FM = Field;
Arc.Type = PrinceDormand78;
Arc.InitialStepSize = 10;
Arc.MinStep = 0;
Arc.MaxStep = 30;
Create ReportFile States;
States.Filename = '/out/states.txt';
States.Precision = 17;
States.WriteHeaders = false;
States.FixedWidth = false;
BeginMissionSequence;""", file=script)
    columns = [f"Sat.{frame}.{key}" for frame in ("EarthMJ2000Eq", "EarthFixed", "LocalSEZ")
               for key in ("X Y Z" if frame == "LocalSEZ" else "X Y Z VX VY VZ").split()]
    for t in range(0, int(case["duration_s"])+1, step):
        if t:
            print(f"Propagate Arc(Sat) {{Sat.ElapsedSecs = {step}}};", file=script)
        print("Report States Sat.TAIModJulian " + " ".join(columns) + ";", file=script)
