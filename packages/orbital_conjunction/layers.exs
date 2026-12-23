[
  {:numerics,
   [
     paths: [
       "orbital/conjunction/disc",
       "orbital/conjunction/pc3d_native",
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
       "orbital/conjunction/pc3d.ex",
       "orbital/conjunction/max_probability",
       "orbital/conjunction/offset_variation"
     ]
   ]},
  {:adapter, [paths: ["orbital/conjunction/cdm", "orbital/conjunction/validation_records"]]},
  {:screening, [paths: ["orbital/conjunction/screening"]]},
  {:arcs, [paths: ["orbital/conjunction/avoidance/arc"]]},
  {:sensitivity,
   [
     paths: [
       "orbital/conjunction/avoidance/input",
       "orbital/conjunction/avoidance/sensitivity",
       "orbital/conjunction/avoidance/rescreen"
     ]
   ]},
  {:verification, [paths: ["orbital/conjunction/avoidance/verify"]]},
  {:search, [paths: ["orbital/conjunction/avoidance/search"]]},
  {:trade_report, [paths: ["orbital/conjunction/avoidance/report_spec"]]},
  {:avoidance, [paths: ["orbital/conjunction/avoidance.ex"]]},
  {:catalog, [paths: ["orbital/conjunction/artifact_catalog"]]}
]
