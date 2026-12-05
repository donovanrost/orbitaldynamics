# Spec declarations read like attributes, so they are exported without parentheses;
# packages that declare specs add `import_deps: [:orbital_artifact]`.
spec_dsl = [
  field: 2,
  field: 3,
  field: 4,
  schema_contract_field: 0,
  schema_contract_field: 1,
  schema_version_field: 0,
  artifact_type_field: 0,
  model_limits: 1,
  assumptions: 1
]

[
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"],
  locals_without_parens: spec_dsl,
  export: [locals_without_parens: spec_dsl]
]
