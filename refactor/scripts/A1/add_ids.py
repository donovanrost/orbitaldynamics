#!/usr/bin/env python3 -I
"""A1: add `@callback id/0` to behaviours and `def id` to every implementing module.

Idempotent. Run from the repository root.
"""
import re, pathlib

ROOT = pathlib.Path(".")
CORE = "packages/orbital_core/lib/orbital_dynamics/"

BEHAVIOURS = {
    "propagator.ex": ("OrbitalDynamics.Propagator", "propagator"),
    "environment/provider.ex": ("OrbitalDynamics.Environment.Provider", "environment provider"),
    "event_detector.ex": ("OrbitalDynamics.EventDetector", "event detector"),
    "mission_analysis/model.ex": ("OrbitalDynamics.MissionAnalysis.Model", "mission model"),
    "mission_analysis/path/check.ex": ("OrbitalDynamics.MissionAnalysis.Path.Check", "path check"),
    "mission_analysis/resource/generation.ex": ("OrbitalDynamics.MissionAnalysis.Resource.Generation", "resource generation model"),
    "mission_analysis/resource/model.ex": ("OrbitalDynamics.MissionAnalysis.Resource.Model", "resource model"),
    "mission_analysis/scheduling/strategy.ex": ("OrbitalDynamics.MissionAnalysis.Scheduling.Strategy", "scheduling strategy"),
}

# file (under core lib) -> id ; the behaviour is read from the file's @behaviour line
IMPLS = {
    "propagators/two_body.ex": "two_body",
    "propagators/two_body_drag.ex": "two_body_drag",
    "propagators/two_body_nx.ex": "two_body_nx",
    "propagators/two_body_nx_compiled.ex": "two_body_nx_compiled",
    "propagators/two_body_exla_cpu.ex": "two_body_exla_cpu",
    "propagators/j2.ex": "j2",
    "propagators/j2_drag.ex": "j2_drag",
    "propagators/j2_exla_cpu.ex": "j2_exla_cpu",
    "environment/constant_earth_rotation_provider.ex": "constant_earth_rotation_provider",
    "environment/tabular_earth_orientation_provider.ex": "tabular_earth_orientation_provider",
    "environment/fixed_sun_provider.ex": "fixed_sun_provider",
    "environment/exponential_atmosphere_provider.ex": "exponential_atmosphere_provider",
    "environment/campaign_environment_provider.ex": "campaign_environment_provider",
    "event_detectors/access_windows.ex": "access_windows",
    "event_detectors/nodes.ex": "nodes",
    "event_detectors/target_visibility.ex": "target_visibility",
    "event_detectors/apsides.ex": "apsides",
    "event_detectors/eclipses.ex": "eclipses",
    "event_detectors/ground_track_crossings.ex": "ground_track_crossings",
    "mission_analysis/models/imaging.ex": "mission_analysis.model.imaging",
    "mission_analysis/models/illumination.ex": "mission_analysis.model.illumination",
    "mission_analysis/models/fixed_attitude.ex": "mission_analysis.model.fixed_attitude",
    "mission_analysis/path/checks/angular.ex": "mission_analysis.path_check.angular",
    "mission_analysis/path/checks/reflected_beam.ex": "mission_analysis.path_check.reflected_beam",
    "mission_analysis/resource/generation/solar_array.ex": "mission_analysis.resource_generation.solar_array",
    "mission_analysis/resource/generation/declared.ex": "mission_analysis.resource_generation.declared",
    "mission_analysis/resource/battery.ex": "mission_analysis.resource.battery",
    "mission_analysis/resource/reaction_wheels.ex": "mission_analysis.resource.reaction_wheels",
    "mission_analysis/resource/thermal.ex": "mission_analysis.resource.thermal",
    "mission_analysis/scheduling/greedy.ex": "mission_analysis.scheduling.greedy",
    "mission_analysis/scheduling/reassignment.ex": "mission_analysis.scheduling.reassignment",
    "mission_analysis/scheduling/replacement.ex": "mission_analysis.scheduling.replacement",
}


def add_callback(path, label):
    p = ROOT / (CORE + path)
    s = p.read_text()
    if "@callback id()" in s:
        return
    # insert before the first @callback line
    m = re.search(r"^  @callback ", s, re.M)
    line = f'  @doc "Stable artifact identifier of this {label} (lower_snake, dotted); never a module name."\n  @callback id() :: String.t()\n'
    s = s[: m.start()] + line + s[m.start():]
    p.write_text(s)


def add_impl(path, ident):
    p = ROOT / (CORE + path)
    s = p.read_text()
    if re.search(r"^\s*def id(\(\))?,? do", s, re.M):
        return
    lines = s.split("\n")
    bi = next(i for i, l in enumerate(lines) if re.match(r"\s*@behaviour [\w.]+$", l))
    indent = re.match(r"\s*", lines[bi]).group(0)
    behaviour = lines[bi].split()[1]
    use_impl = "@impl" in s
    i = bi + 1
    # skip declarations that conventionally follow @behaviour
    while i < len(lines):
        l = lines[i]
        if l.strip() == "" or re.match(r"\s*(alias|import|require|use|@behaviour)\b", l):
            if re.match(r"\s*(alias|import|require|use)\b.*\{\s*$", l):
                while "}" not in lines[i]:
                    i += 1
            i += 1
        else:
            break
    # back up over trailing blank lines so the def sits in its own paragraph
    j = i
    while j > bi + 1 and lines[j - 1].strip() == "":
        j -= 1
    block = [""]
    if use_impl:
        block.append(f"{indent}@impl {behaviour}")
    block.append(f'{indent}def id, do: "{ident}"')
    lines[j:j] = block
    p.write_text("\n".join(lines))


for f, (_b, label) in BEHAVIOURS.items():
    add_callback(f, label)
for f, ident in IMPLS.items():
    add_impl(f, ident)
