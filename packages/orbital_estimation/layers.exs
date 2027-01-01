[
  {:native, [paths: ["orbital/estimation/native"]]},
  {:algebra, [paths: ["orbital/estimation/measurement"]]},
  {:derivatives, [paths: ["orbital/estimation/station/differential"]]},
  {:atmosphere,
   [paths: ["orbital/estimation/station/atmosphere", "orbital/estimation/station/frequency"]]},
  {:geometry,
   [
     paths: [
       "orbital/estimation/station/native",
       "orbital/estimation/station/geometry",
       "orbital/estimation/station/ionosphere"
     ]
   ]},
  {:models,
   [
     paths: [
       "orbital/estimation/gnss",
       "orbital/estimation/station.ex",
       "orbital/estimation/result",
       "orbital/estimation/problem"
     ]
   ]},
  {:adapter, [paths: ["orbital/estimation/tdm"]]},
  {:linearization, [paths: ["orbital/estimation/linearization", "orbital/estimation/fit"]]},
  {:filter_algebra,
   [paths: ["orbital/estimation/filter/algebra", "orbital/estimation/filter/sigma.ex"]]},
  {:filter_models,
   [paths: ["orbital/estimation/filter/result", "orbital/estimation/filter/observation"]]},
  {:filter_arc,
   [paths: ["orbital/estimation/filter/arc", "orbital/estimation/filter/sigma_arc"]]},
  {:filter, [paths: ["orbital/estimation/filter.ex"]]},
  {:fit, [paths: ["orbital/estimation.ex"]]},
  {:evidence, [paths: ["orbital/estimation/evidence", "orbital/estimation/evidence.ex"]]}
]
