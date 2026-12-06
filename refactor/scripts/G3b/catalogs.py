#!/usr/bin/env python3 -I
"""G3b: split CentralCatalog into per-package ArtifactCatalogs (campaign, replanning) from the rename maps."""
import os, re
cp = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/central_catalog.ex"
cc = open(cp).read()
mods = re.findall(r"^    (OrbitalDynamics\.[\w.]+),?$", cc, re.M)
own = {}
for pkg in ("campaign", "replanning"):
    for a, b in re.findall(r'\{"([\w.]+)", "([\w.]+)"\}', open(f"refactor/renames/orbital_{pkg}.exs").read()):
        own[a] = pkg
keep = [m for m in mods if m not in own]
for pkg, ns in (("campaign", "Campaign"), ("replanning", "Replanning")):
    ms = sorted(m for m in mods if own.get(m) == pkg)
    body = ",\n".join(f"      {m}" for m in ms)
    path = f"packages/orbital_{pkg}/lib/orbital_dynamics/{pkg}/artifact_catalog.ex"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write(f'''defmodule OrbitalDynamics.{ns}.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_{pkg}: the contract modules this package owns.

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
    print(pkg, len(ms))
new = re.sub(r"  @modules \[.*?\n  \]\n", "  @modules [\n" + ",\n".join(f"    {m}" for m in keep) + "\n  ]\n", cc, flags=re.S)
open(cp, "w").write(new)
print("kept in central:", keep)
