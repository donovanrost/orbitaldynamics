# Result artifacts are validated through a registered extension; use the catalogue-only one here.
Application.put_env(:orbital_studies, :study_result_artifact_extensions, [
  Orbital.Studies.TestSupport.CatalogValidationExtension
])

ExUnit.start(exclude: [:integration])

Code.require_file("../../../tools/test_support/portable_artifact.exs", __DIR__)
