# Real model_acceptance_report.v1 artifacts built by the producer (study_results holds none).
alias OrbitalDynamics.Validation

models = ["orbit_data.simple_json", "event.access_windows", "propagator.two_body", "missing.model"]

[
  Validation.model_acceptance_report(models, intended_use: :operational_import),
  Validation.model_acceptance_report(["propagator.two_body"], intended_use: :analysis),
  Validation.model_acceptance_report(["propagator.j2", "event.eclipses"], intended_use: :demonstration)
]
