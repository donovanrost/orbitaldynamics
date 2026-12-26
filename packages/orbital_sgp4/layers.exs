[
  {:kernel, paths: ["orbital/sgp4/native.ex", "orbital/sgp4/error.ex"]},
  {:model, paths: ["orbital/sgp4.ex"]},
  {:adapters,
   paths: [
     "orbital/sgp4/batch.ex",
     "orbital/sgp4/disagreement.ex",
     "orbital/sgp4/trajectory_provider.ex",
     "orbital/sgp4/propagator.ex",
     "orbital/sgp4/validation_records.ex"
   ]}
]
