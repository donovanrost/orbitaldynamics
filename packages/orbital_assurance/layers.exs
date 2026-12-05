# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Validation records, registry and tolerance policy.
  {:model_validation,
   [
     paths: [
       "orbital/assurance/model_validation"
     ]
   ]},
  # Model-acceptance, safety-case and dependency-policy reports.
  {:validation,
   [
     paths: [
       "orbital/assurance/validation"
     ]
   ]},
  # The package's artifact catalogue (lists the specs above).
  {:catalog,
   [
     paths: [
       "orbital/assurance/artifact_catalog"
     ]
   ]}
]
