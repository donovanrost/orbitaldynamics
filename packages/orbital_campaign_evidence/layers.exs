# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Shared helpers that every family and branch builder reads and that read nothing above them.
  {:common,
   [
     paths: [
       "orbital/campaign_evidence/availability_reasons",
       "orbital/campaign_evidence/collection_latency_objective_type",
       "orbital/campaign_evidence/common",
       "orbital/campaign_evidence/feedback",
       "orbital/campaign_evidence/review_services",
       "orbital/campaign_evidence/target_observation_objective_type"
     ]
   ]},
  # Families, source reports, pressure branches and the rest of the producers.
  {:producers,
   [
     paths: [
       "orbital"
     ]
   ]},
  # Hand-written contract validators; they read producers.
  {:contracts,
   [
     paths: [
       "orbital/campaign_evidence/contracts"
     ]
   ]}
]
