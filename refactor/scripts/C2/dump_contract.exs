# Prints the legacy registry entry of a contract as JSON (field order matters to the converter).
#
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/C2/dump_contract.exs campaign_plan.v1 > /tmp/campaign_plan.contract.json
[name] = System.argv()
{:ok, contract} = OrbitalDynamics.Schema.contract(name)
IO.puts(JSON.encode!(Map.delete(contract, "spec_module")))
