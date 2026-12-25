"""Extract published CARA comparison statistics without rerunning Monte Carlo."""
from scipy.special import betaincinv
from variation_reference import csv, hashes, json, openpyxl, out, Path, source, xlrd


def rows(name):
    data = openpyxl.load_workbook(source(Path(name)), read_only=True, data_only=True).active.values
    keys = next(data)
    return [dict(zip(keys, r)) for r in data if r[0]]


cases = {}
for r in rows("DataFiles/PcTestCaseCDMs/CARA_PcMethod_Test_Conjunctions.xlsx"):
    cases[r["Conjunction_ID"]] = dict(nc=r["Nc3D"], hits=r["NhitSDMC"], trials=r["NtotSDMC"],
                                      lo=r["PcSDMCLo"], hi=r["PcSDMCHi"], violations=r["ViolationsNc3D"])

base = "DistributedMatlab/ProbabilityOfCollision/Pc3D_Hall_Utils/"
limits = rows(base + "Input_AlfanoTestCases_Pc3D/Alfano09_CARA_Supplementary_Data.xlsx")
table = source(Path(base + "Output_AlfanoTestCases_Pc3D/A09TestCases_01_12_Distributed.csv"))
for r, limit in zip(csv.DictReader(table.open()), limits, strict=True):
    assert int(r["Case"]) == limit["CaseNumber"]
    cases["Spreadsheet" + r["Case"]] = dict(
        nc=float(r["CARA_Pc3D"]), half_s=limit["A09_FinalTime_s"], hits=int(r["CARA_MCHits"]),
        trials=int(r["CARA_MCTrials"]), lo=float(r["CARA_PcMCLo95"]), hi=float(r["CARA_PcMCHi95"]))

    # Read the lower triangle throughout. The arithmetic mean of both
    # triangles makes the case 6 state covariances indefinite.
    book = source(Path("DataFiles/AlfanoInputData/Alfano_2009_Test_Cases") /
                  f"Case{r['Case']} data at TCA.xls")
    sheet = xlrd.open_workbook(str(book)).sheet_by_index(0)
    cases["Spreadsheet" + r["Case"]]["covariances"] = [
        [[sheet.cell_value(base + max(i, j), min(i, j)) / 1e6 for j in range(6)]
         for i in range(6)] for base in (12, 30)]

assert len(cases) == 65
# Invert the exact equal-tailed binomial tests once, offline.
for case in cases.values():
    k, n = case["hits"], case["trials"]
    for level in (3, 6):
        tail = 0.5 * 10**-level
        case[f"interval_{level}"] = [betaincinv(k, n-k+1, tail), betaincinv(k+1, n-k, 1-tail)]
(out / "pc3d.json").write_text(json.dumps(dict(sources=hashes, cases=cases), indent=2, sort_keys=True) + "\n")
