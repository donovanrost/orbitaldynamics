"""Generate independent Hall diagnostics from a local pinned CARA checkout.

Run with Python 3.11, numpy, scipy, openpyxl and xlrd. The integration uses
SciPy's DOP853 with a Cartesian variational system and independent quadrature.
"""
import csv
import hashlib
import json
import re
import sys
from pathlib import Path

import mpmath as mp
import numpy as np
import openpyxl
import xlrd
from scipy.integrate import solve_ivp
from scipy.linalg import block_diag
from scipy.optimize import minimize_scalar
from scipy.special import ndtr, erfcinv, roots_legendre

root = Path(sys.argv[1])
out = Path(__file__).resolve().parents[1] / "test/fixtures/cara"
mu = 398600.4418
hashes = {}


def source(path):
    p = root / path
    hashes[str(path)] = hashlib.sha256(p.read_bytes()).hexdigest()
    return p


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def from_cdm(p):
    objects = []
    for block in re.split(r"(?m)^OBJECT\s*=\s*OBJECT[12]", p.read_text())[1:]:
        fields = dict(re.findall(r"(?m)^([A-Z_]+)\s*=\s*([-+.\deE]+)(?:\s|$)", block))
        state = np.array([float(fields[k]) for k in ("X", "Y", "Z", "X_DOT", "Y_DOT", "Z_DOT")])
        axes = ["R", "T", "N", "RDOT", "TDOT", "NDOT"]
        cov = np.array([[float(fields[f"C{axes[max(i,j)]}_{axes[min(i,j)]}"]) / 1e6
                         for j in range(6)] for i in range(6)])
        r, n = unit(state[:3]), unit(np.cross(state[:3], state[3:]))
        rotation = np.column_stack([r, np.cross(n,r), n])
        transform = block_diag(rotation,rotation)
        objects.append((state,transform @ cov @ transform.T))
    return objects


def dataset():
    base = Path("DataFiles/PcTestCaseCDMs")
    sheet = openpyxl.load_workbook(source(base/"CARA_PcMethod_Test_Conjunctions.xlsx"),
                                   read_only=True, data_only=True).active.values
    keys = next(sheet)
    for values in sheet:
        row = dict(zip(keys, values))
        key = row["Conjunction_ID"]
        if key:
            yield key, row["HBR_m"]/1000, from_cdm(source(base/(key+".cdm"))), {
                "pc_sdmc": row["PcSDMC"], "lo95": row["PcSDMCLo"], "hi95": row["PcSDMCHi"],
                "nc3d": row["Nc3D"]}
    base = Path("DataFiles/SampleCDMs")
    for path in sorted((root/base).glob("*.cdm")):
        if not path.name.startswith(("Alfano","Omitron")):
            continue
        p = source(base/path.name)
        hbr = re.search(r"COMMENT HBR\s*=\s*([\d.]+)", p.read_text())
        radius = float(hbr[1]) if hbr else 20
        mc = {}
        if path.name.startswith("Omitron"):
            i = int(path.name.split("_")[1][-2:])-1
            if i < 6:
                radius = [20,100,100,100,20,20][i]
                mc = {"pc_mc": [.420,.0030216,.0026516,.0024989,.00170,.24098][i]}
        yield path.stem, radius/1000, from_cdm(p), mc
    path = Path("DistributedMatlab/ProbabilityOfCollision/Pc3D_Hall_Utils/Output_AlfanoTestCases_Pc3D/A09TestCases_01_12_Distributed.csv")
    for row in csv.DictReader(source(path).open()):
        n = row["Case"]
        path = Path("DataFiles/AlfanoInputData/Alfano_2009_Test_Cases")/f"Case{n} data at TCA.xls"
        s = xlrd.open_workbook(str(source(path))).sheet_by_index(0)
        objects = []
        for i in (4,22):
            x = np.array(s.row_values(i)[:3] + s.row_values(i+4)[:3])/1000
            cov = np.array([s.row_values(j)[:6] for j in range(i+8,i+14)])/1e6
            objects.append((x,(cov+cov.T)/2))
        yield "Spreadsheet"+n,float(row["HBR"])/1000,objects,{"pc_mc": float(row["CARA_PcMC"])}


def arc(obj, stop):
    x, cov = obj

    def rhs(t, y):
        r = y[:3]
        d = np.linalg.norm(r)
        stm = y[6:].reshape(6,6)
        gradient = mu/d**3*(3*np.outer(r,r)/d**2-np.eye(3))
        return np.r_[y[3:6],-mu*r/d**3,stm[3:].ravel(),(gradient@stm[:3]).ravel()]

    sol = solve_ivp(rhs,(0,stop),np.r_[x,np.eye(6).ravel()],method="DOP853",
                    rtol=3e-14,atol=2e-14,dense_output=True)
    if not sol.success:
        raise ValueError(sol.message)

    def sample(t):
        y = sol.sol(t).T
        phi = y[:,6:].reshape(-1,6,6)[:,:3]
        return y[:,:6], phi @ cov @ phi.transpose(0,2,1)
    return sample


def plane(dr,dv):
    n = unit(dv)
    seed = np.zeros_like(n)
    np.put_along_axis(seed,np.argmin(abs(n),axis=1)[:,None],1,axis=1)
    u = unit(np.cross(n,seed))
    return np.stack([u,np.cross(n,u),n],axis=1)


nodes, weights = roots_legendre(160)
theta = np.pi*nodes/2
# Integrate the conditional Gaussian on the minor axis in standard deviations.
# A sine substitution regularizes both square-root chord endpoints.
def probability(d,v,c,r):
    basis = plane(d,v)[:,:2]
    vals, rot = np.linalg.eigh(basis @ c @ basis.transpose(0,2,1))
    if (vals[:,0] < (1e-4*r)**2).any():
        raise ValueError("projected_covariance_requires_remediation")
    sigma = np.sqrt(vals)
    m = abs((rot.transpose(0,2,1) @ basis @ d[:,:,None])[:,:,0])
    z,x = m.T
    sz,sx = sigma.T
    lo,hi = np.maximum(-39,(z-r)/sz), np.minimum(39,(z+r)/sz)
    a,b = (lo+hi)[:,None]/2,np.maximum(0,hi-lo)[:,None]/2
    u = a+b*np.sin(theta)
    edge = abs(z[:,None]-u*sz[:,None])
    h = np.sqrt(np.maximum(0,(r-edge)*(r+edge)))
    left = (x[:,None]-h)/sx[:,None]
    right = (x[:,None]+h)/sx[:,None]
    integrand = np.exp(-u*u/2)*(ndtr(-left)-ndtr(-right))
    return (integrand @ (np.cos(theta)*weights))*b[:,0]*np.sqrt(np.pi/8)


def reference(objects,r):
    (p,a),(s,b) = objects
    dr,dv = (p-s).reshape(2,3)
    speed = np.linalg.norm(dv)
    if not speed:
        return {"reason":"zero_relative_speed"}
    q = plane(dr[None],dv[None])[0]
    c = q @ (a+b)[:3,:3] @ q.T
    if min(np.linalg.eigvalsh(c)) <= 0:
        return {"reason":"coppola_bounds_unavailable"}
    # The conditional variance can lose several digits in elongated encounters.
    mp.mp.dps = 40
    basis = mp.matrix(q.tolist())
    full = basis*mp.matrix(((a+b)[:3,:3]).tolist())*basis.T
    coeff = mp.lu_solve(full[:2,:2],full[:2,2])
    variance = float(full[2,2]-(coeff.T*full[:2,2])[0])
    beta = np.array(list(coeff),dtype=float)
    offset = beta @ (q@dr)[:2]
    spread = np.sqrt(2)*erfcinv(1e-16)*np.sqrt(variance)
    lo = (offset-spread-r*np.sqrt(1+beta@beta))/speed
    hi = (offset+spread+r*np.linalg.norm(beta))/speed
    width = max(abs(lo),abs(hi),hi-lo)
    probs = []
    for sign in [-1,1]:
        first,second = (arc(obj,sign*width) for obj in objects)

        def evaluate(ts):
            x,c1 = first(ts)
            y,c2 = second(ts)
            diff = x-y
            return probability(diff[:,:3],diff[:,3:],c1+c2,r)

        grid = np.linspace(0,sign*width,5001)
        values = np.concatenate([evaluate(t) for t in np.array_split(grid,16)])
        probs.extend([values[0],values.min(),values.max()])
        for direction in [-1,1]:
            y = values*direction
            turning = np.where((y[1:-1]<y[:-2]) & (y[1:-1]<y[2:]))[0]+1
            for i in turning:
                bounds = sorted(grid[[i-1,i+1]])
                result = minimize_scalar(lambda t: direction*evaluate(np.array([t]))[0],
                                         bounds=bounds,method="bounded",
                                         options={"xatol":width*1e-11})
                probs.append(direction*result.fun)
    p0 = probs[0]
    low,high = min(probs),max(probs)
    return {"nominal":p0,"minimum":low,"maximum":high,"half_width_s":width,
            "metric":np.log10(high)-np.log10((p0+low)/2) if p0+low else None}


def main():
    for path in ("DistributedMatlab/Maximum2DPc/UnitTests/DilutionMaxPc_UnitTest.m",
                 "DistributedMatlab/MonteCarloPc/UnitTests/Pc_MC_Kep2body_parallel_UnitTest.m",
                 "DistributedMatlab/ProbabilityOfCollision/UnitTests/Pc3D_Hall_UnitTest.m"):
        source(path)
    rows = []
    for key,r,objects,mc in dataset():
        print(key,flush=True)
        row = {"id":key,"radius_km":r,"mc":mc}
        if not key[0].isdigit():
            row["objects"] = [{"state":x.tolist(),"covariance":((c+c.T)/2).tolist()} for x,c in objects]
        try:
            row.update(reference(objects,r))
        except ValueError as exc:
            row["reason"] = str(exc)
        rows.append(row)
    (out/"offset_variation.json").write_text(json.dumps({"sources":hashes,"cases":rows},
                    allow_nan=False,sort_keys=True,indent=2)+"\n")


if __name__ == "__main__":
    main()
