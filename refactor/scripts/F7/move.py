#!/usr/bin/env python3
"""F7: move orbital_planning files into the new packages (git mv), split catalog, layers, tests."""
import os, re, subprocess, sys, collections
sys.path.insert(0, os.path.dirname(__file__))
import assign
ROOT = os.getcwd()
PL = "packages/orbital_planning"
PK = {"activity":"orbital_activity","governance":"orbital_governance","timeline":"orbital_timeline",
      "link":"orbital_link","resources":"orbital_resources","contacts":"orbital_contacts"}
def sh(*a): subprocess.check_call(a)
def mv(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True); sh("git","mv",src,dst)

# ---- catalog entries
cat = open(f"{PL}/lib/orbital_dynamics/planning/artifact_catalog.ex").read()
entries = re.findall(r"^\s+(OrbitalDynamics\.[\w.]+),?$", cat.split("def contract_modules")[1], re.M)
import graph
by = collections.defaultdict(list)
for m in entries:
    by[assign.pkg_of(graph.mods[m])].append(m)
CATNAME = {"activity":"OrbitalDynamics.Activity.ArtifactCatalog","governance":"OrbitalDynamics.Governance.ArtifactCatalog",
 "timeline":"OrbitalDynamics.Timeline.ArtifactCatalog","link":"OrbitalDynamics.Link.ArtifactCatalog",
 "resources":"OrbitalDynamics.Resources.ArtifactCatalog","contacts":"OrbitalDynamics.Contacts.ArtifactCatalog"}
CATFILE = {"activity":"activity","governance":"governance","timeline":"timeline","link":"link","resources":"resources","contacts":"contacts"}
files_by_pkg = collections.defaultdict(list)
for f in assign.files:
    p = assign.pkg_of(f)
    if p=="catalog": continue
    files_by_pkg[p].append(f)
# move lib files
for p, fs in files_by_pkg.items():
    for f in fs:
        if f.startswith("mix/"):
            mv(f"{PL}/lib/{f}", f"packages/{PK[p]}/lib/{f}")
        else:
            mv(f"{PL}/lib/{f}", f"packages/{PK[p]}/lib/{f}")
# contact direction
mv("packages/orbital_foundation/lib/orbital/foundation/contact_direction.ex","packages/orbital_activity/lib/orbital/activity/contact_direction.ex")
# priv
for f in os.listdir(f"{PL}/priv/policy_bundles"):
    mv(f"{PL}/priv/policy_bundles/{f}", f"packages/orbital_governance/priv/policy_bundles/{f}")
# catalogs
for p, mods in by.items():
    name = CATNAME[p]; pk = PK[p]
    body = ",\n".join(f"      {m}" for m in sorted(mods))
    path = f"packages/{pk}/lib/orbital_dynamics/{CATFILE[p]}/artifact_catalog.ex"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path,"w").write(f'''defmodule {name} do
  @moduledoc """
  Artifact catalogue of {pk}: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
{body}
    ]
  end
end
''')
sh("git","rm","-q","-f",f"{PL}/lib/orbital_dynamics/planning/artifact_catalog.ex")
print({p:len(m) for p,m in by.items()})
