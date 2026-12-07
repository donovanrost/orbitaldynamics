#!/bin/sh
# P5h item 3: move the scheduler_handoff_manifest.v2 spec (+ its manifest-level checks and the
# rows JSON Schema) from orbital_replanning to orbital_review. Run from the repo root.
set -e
R=packages/orbital_replanning/lib/orbital/replanning/handoff_manifest
V=packages/orbital_review/lib/orbital/review/handoff_manifest
mkdir -p $V/manifest_spec
git mv $R/manifest_spec.ex $V/manifest_spec.ex
git mv $R/manifest_spec/checks.ex $V/manifest_spec/checks.ex
git mv $R/manifest_spec/contracts.ex $V/manifest_spec/contracts.ex
git mv $R/rows.schema.json $V/rows.schema.json
grep -rl "Orbital\.Replanning\.HandoffManifest\.ManifestSpec" packages --include='*.ex' --include='*.exs' | xargs perl -pi -e 's/\bOrbital\.Replanning\.HandoffManifest\.ManifestSpec\b/Orbital.Review.HandoffManifest.ManifestSpec/g'
