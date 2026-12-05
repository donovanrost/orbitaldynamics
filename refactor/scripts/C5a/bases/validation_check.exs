# Checks of the curated reference fixture reports, labelled as the contract artifact.
alias Orbital.Artifact.Spec.Equivalence

"study_results"
|> Equivalence.find_artifacts(&match?(%{"schema_contract" => "validation_reference_report.v1", "checks" => [_ | _]}, &1))
|> Enum.flat_map(& &1["checks"])
|> Enum.map(&Map.put(&1, "schema_contract", "validation_check.v1"))
|> Enum.uniq()
