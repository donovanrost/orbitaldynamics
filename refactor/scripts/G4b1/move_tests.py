#!/usr/bin/env python3 -I
"""G4b1: git mv the self-contained tests into their owning packages and rename the test modules."""
import subprocess, pathlib, re
root = pathlib.Path(__file__).resolve().parents[3]
D = 'packages/orbital_dynamics/test/orbital_dynamics/'
moves = [
 ('event_detectors/access_windows_test.exs', 'orbital_events', 'orbital/events/event_detectors/access_windows_test.exs', 'Orbital.Events.EventDetectors.AccessWindowsTest'),
 ('event_detectors/eclipses_test.exs', 'orbital_events', 'orbital/events/event_detectors/eclipses_test.exs', 'Orbital.Events.EventDetectors.EclipsesTest'),
 ('event_detectors/ground_track_crossings_test.exs', 'orbital_events', 'orbital/events/event_detectors/ground_track_crossings_test.exs', 'Orbital.Events.EventDetectors.GroundTrackCrossingsTest'),
 ('event_detectors/target_visibility_test.exs', 'orbital_events', 'orbital/events/event_detectors/target_visibility_test.exs', 'Orbital.Events.EventDetectors.TargetVisibilityTest'),
 ('orbit_elements_test.exs', 'orbital_foundation', 'orbital/foundation/orbit_elements_test.exs', 'Orbital.Foundation.OrbitElementsTest'),
 ('units_test.exs', 'orbital_foundation', 'orbital/foundation/units_test.exs', 'Orbital.Foundation.UnitsTest'),
 ('source_bound_provider_test.exs', 'orbital_astro', 'orbital/astro/environment/source_bound_provider_test.exs', 'Orbital.Astro.Environment.SourceBoundProviderTest'),
 ('campaign_environment_validation_reuse_test.exs', 'orbital_astro', 'orbital/astro/environment/campaign_environment_validation_reuse_test.exs', 'Orbital.Astro.Environment.CampaignEnvironmentValidationReuseTest'),
 ('study_test.exs', 'orbital_studies', 'orbital/studies/study_test.exs', 'Orbital.Studies.StudyTest'),
]
for src, pkg, dst, mod in moves:
    s = root/D/src; d = root/'packages'/pkg/'test'/dst
    if not s.exists(): continue
    d.parent.mkdir(parents=True, exist_ok=True)
    subprocess.check_call(['git', 'mv', str(s), str(d)], cwd=root)
    t = d.read_text()
    t = re.sub(r'^defmodule \S+ do', f'defmodule {mod} do', t, count=1, flags=re.M)
    d.write_text(t)
