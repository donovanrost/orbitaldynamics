"""B3b: file -> package assignment shared by the move scripts (paths relative to packages/orbital_mission_analysis)."""
import re, os

MA = "lib/orbital_dynamics/mission_analysis/"
REFLECTOR = ["models/illumination", "path/checks/reflected_beam", "path/beam_intervals"]
VERIF = ["plan_validation"]
BENCH = ["constellation_assessment", "maintenance_work_benchmark",
         "service_workload"]
REF = ["reference_mission", "reference_resolution", "refined_screen", "j2_sampler", "orbit_design",
       "models/imaging", "path/limb_intervals", "path/reference", "resource/idle_battery",
       "resource/reference", "scheduling/reference", "attitude/reference", "plan_revision",
       "operations", "constellation_benchmark", "constellation_scaling", "reaction_wheel_quality_cases", "attitude_path_check", "baseline_check", "wheel_check", "verification_baseline"]
TASKS = {"validate": "verif", "assessment": "bench", "benchmark": "bench", "maintenance_benchmark": "bench",
         "workload": "bench"}

def lib_pkg(path):
    if path.startswith("lib/mix/tasks/"):
        n = path.split("orbital_dynamics.mission.")[1].rsplit(".ex", 1)[0]
        return TASKS.get(n, "ref")
    if not path.startswith(MA):
        return "engine"
    r = path[len(MA):].rsplit(".ex", 1)[0]
    for pkg, lst in (("reflector", REFLECTOR), ("verif", VERIF), ("bench", BENCH), ("ref", REF)):
        for p in lst:
            if r == p or r.startswith(p + "/"):
                return pkg
    return "engine"

# Markers that tie a test to a package (checked in order of precedence bench > ref > verif > reflector).
MARK = {
  "bench": r"ConstellationAssessment|MaintenanceWorkBenchmark|ServiceWorkload",
  "ref": r"ConstellationBenchmark|ConstellationScaling|ReactionWheelQualityCases|ReferenceMission|ReferenceResolution|RefinedScreen|J2Sampler|OrbitDesign|Models\.Imaging|\bImaging\b|LimbIntervals|Path\.Reference|Resource\.Reference|Scheduling\.Reference|Attitude\.Reference|PlanRevision|Operations\.|MissionAnalysis\.Operations|IdleBattery|AttitudePathCheck|BaselineCheck|WheelCheck|VerificationBaseline|IndependentPlanFixture|Mix\.Tasks\.OrbitalDynamics\.Mission|priv/studies|priv/validation|\bReference\.",
  "verif": r"PlanValidation",
  "reflector": r"Illumination|ReflectedBeam|BeamIntervals",
}
def test_pkg(path, text):
    if path.startswith("test/mix/tasks/"):
        n = path.split("orbital_dynamics.mission.")[1].rsplit("_test.exs", 1)[0]
        n = {"advance":"revision","opportunities":"run","path":"run","resource":"run","solar":"run"}.get(n, n)
        return "bench" if n == "validate" else TASKS.get(n, "ref")
    # Cross-checks of the independent validator need the engine and the reference app, so they live
    # in orbital_bench (the only package allowed to depend on everything).
    if path.endswith("refined_fleet_digest_test.exs"):  # tests dev/refined_fleet_digest.exs
        return "bench"
    if re.search(MARK["verif"], text):
        return "bench"
    for pkg in ("bench", "ref", "reflector"):
        if re.search(MARK[pkg], text):
            return pkg
    return "engine"

DIRS = {"engine": "orbital_mission_analysis", "reflector": "orbital_reflector",
        "ref": "orbital_mission_reference", "verif": "orbital_mission_verification",
        "bench": "orbital_bench"}

def study_pkg(name):
    # Studies reference each other by sibling file name (illumination_* -> reference_*, and
    # constellation/operations studies -> reflect_like_*), so they all stay in one package
    # (DEC-B3b-4).
    return "ref"
