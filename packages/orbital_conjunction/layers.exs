[
  {:numerics,
   [
     paths: [
       "orbital/conjunction/disc",
       "orbital/conjunction/kepler",
       "orbital/conjunction/covariance"
     ]
   ]},
  {:projection, [paths: ["orbital/conjunction/encounter"]]},
  {:geometry, [paths: ["orbital/conjunction/close_approach"]]},
  {:assessment,
   [
     paths: [
       "orbital/conjunction.ex",
       "orbital/conjunction/max_probability",
       "orbital/conjunction/offset_variation"
     ]
   ]},
  {:adapter, [paths: ["orbital/conjunction/cdm", "orbital/conjunction/validation_records"]]},
  {:screening, [paths: ["orbital/conjunction/screening"]]},
  {:catalog, [paths: ["orbital/conjunction/artifact_catalog"]]}
]
