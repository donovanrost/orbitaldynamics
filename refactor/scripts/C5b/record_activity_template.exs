# Records the old activity_template.v1 validator (HEAD~ version of ContractChecks, which
# record_snapshot.exs cannot restore: its module name is a prefix of the contract module's).
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/C5b/record_activity_template.exs <git-rev>
alias Orbital.Artifact.Spec.Equivalence
[rev] = System.argv()
root = Path.expand("../../..", __DIR__)
path = "packages/orbital_planning/lib/orbital_dynamics/activity_template_catalog/contract_checks.ex"
{src, 0} = System.cmd("git", ["show", "#{rev}:#{path}"], cd: root)
src |> String.replace("OrbitalDynamics.ActivityTemplateCatalog.ContractChecks", "Legacy.TemplateChecks") |> Code.compile_string()

defmodule Legacy.TemplateContract do
  @behaviour Orbital.Artifact.Contract
  @entry %{
    "schema_contract" => "activity_template.v1",
    "artifact_family" => "activity_template",
    "schema_version" => 1,
    "required_fields" => ["schema_contract", "id", "activity_type", "template_version", "validation_level", "known_limits"],
    "optional_fields" => ["display_name", "description", "required_fields", "optional_fields", "default_fields", "field_count", "required_field_count", "optional_field_count", "lifecycle_defaults", "operational_hints", "subsystem_state_hints", "resource_hints", "precondition_hints", "assumptions"],
    "nested_contracts" => []
  }
  @impl true
  def contracts, do: %{"activity_template.v1" => @entry}
  @impl true
  def validate_contract("activity_template.v1", contract, artifact),
    do: Legacy.TemplateChecks.validate([], "$", artifact, contract, OrbitalDynamics.Timeline.capabilities())
end

spec = OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec
artifacts = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
corpus = Equivalence.corpus(spec, artifacts)
out = "../orbital_planning/test/fixtures/equivalence/activity_template.v1.json"
Equivalence.write_snapshot!(out, corpus, Equivalence.contract_issues(Legacy.TemplateContract, "activity_template.v1"))
IO.puts("activity_template.v1: #{length(corpus)} corpus entries -> #{out}")
