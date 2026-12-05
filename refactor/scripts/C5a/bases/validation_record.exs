# Registered validation records, labelled as the contract artifact.
Orbital.Assurance.ModelValidation.registry()
|> Map.values()
|> Enum.sort_by(& &1["id"])
|> Enum.map(&Map.put(&1, "schema_contract", "validation_record.v1"))
