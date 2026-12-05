#!/bin/sh
# E4c: move ModelValidation to orbital_assurance, validation reports from dynamics, RuntimeTelemetry to foundation.
set -e
A=packages/orbital_assurance/lib/orbital_dynamics
git mv packages/orbital_core/lib/orbital_dynamics/model_validation.ex $A/model_validation.ex
git mv packages/orbital_core/lib/orbital_dynamics/model_validation $A/model_validation
D=packages/orbital_dynamics/lib/orbital_dynamics/validation
for f in model_acceptance_report safety_case_summary dependency_policy; do
  git mv $D/$f.ex $A/validation/$f.ex
done
git mv packages/orbital_core/lib/orbital_dynamics/runtime_telemetry.ex packages/orbital_foundation/lib/orbital_dynamics/runtime_telemetry.ex
git mv packages/orbital_core/test/orbital_dynamics/runtime_telemetry_test.exs packages/orbital_foundation/test/orbital_dynamics/runtime_telemetry_test.exs
