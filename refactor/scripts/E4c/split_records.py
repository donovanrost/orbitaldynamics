"""E4c: split the hard-coded ModelValidation records into per-package provider modules."""
import re, sys
root = "packages"
reg = root + "/orbital_assurance/lib/orbital_dynamics/model_validation/registry.ex"
src = open(reg).read()
start = src.index("  @records %{")
end_ = src.index("  @output_ids %{")
body = src[start:end_]
parts = re.split(r'\n(?=    "[a-z0-9_.]+" => %\{)', body)
recs = parts[1:]
recs[-1] = recs[-1].rstrip()
recs[-1] = recs[-1][: recs[-1].rindex("\n  }")]
out = {}
for r in recs:
    r = r.rstrip().rstrip(",")
    out[re.match(r'    "([a-z0-9_.]+)"', r).group(1)] = r

def provider(mod, doc, keys, extra=""):
    entries = ",\n".join(out[k] for k in keys)
    return f'''defmodule {mod} do
  @moduledoc """
  {doc}

  Registered through the `:model_validation_providers` application environment key.
  """

  @behaviour OrbitalDynamics.ModelValidation.Provider
{extra}
  @records %{{
{entries}
  }}

  @impl true
  def records, do: Map.values(@records)
end
'''

assert len(out) == 15, list(out)
astro = ["force_model.atmospheric_drag", "propagator.two_body_drag", "propagator.j2_drag", "propagator.two_body", "propagator.j2"]
files = {
 "orbital_astro/lib/orbital_dynamics/propagators/validation_records.ex": provider(
   "OrbitalDynamics.Propagators.ValidationRecords",
   "Model-validation records for the scalar propagators and the drag force model.", astro,
   "\n  alias OrbitalDynamics.ForceModels.AtmosphericDrag\n  alias OrbitalDynamics.Propagators.{J2Drag, TwoBodyDrag}\n"),
 "orbital_propagators_nx/lib/orbital_dynamics/propagators/nx_validation_records.ex": provider(
   "OrbitalDynamics.Propagators.NxValidationRecords",
   "Model-validation record for the Nx-backed propagators.", ["propagator.two_body_nx"]),
 "orbital_events/lib/orbital_dynamics/events/validation_records.ex": provider(
   "OrbitalDynamics.Events.ValidationRecords",
   "Model-validation records for the sampled event detectors.", [k for k in out if k.startswith("event.")]),
 "orbital_orbit_data/lib/orbital_dynamics/orbit_data/validation_records.ex": provider(
   "OrbitalDynamics.OrbitData.ValidationRecords",
   "Model-validation records for the orbit-data importers.", [k for k in out if k.startswith("orbit_data.")]),
}
for path, text in files.items():
    open(f"{root}/{path}", "w").write(text)
print({k: len(v) for k, v in files.items()})
