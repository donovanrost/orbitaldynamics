# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Activities, timelines, communications, policy and resource planning artifacts.
  {:ops_planning,
   [
     paths: [
       "orbital/governance/authority_context",
       "orbital/governance/maneuver_review",
       "orbital/governance/policy"
     ]
   ]},
  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital/governance/contracts"]]},
  # Spec check modules: read the contract validators and are called by the specs.
  {:spec_checks,
   [
     paths: [
       "orbital/governance/contracts/policy_validation",
       "orbital/governance/authority_context/context_spec/checks",
       "orbital/governance/maneuver_review/recommendation_spec/checks",
       "orbital/governance/maneuver_review/report_spec/checks",
       "orbital/governance/policy/approval_requirement_spec/checks",
       "orbital/governance/policy/policy_bundle_spec/checks",
       "orbital/governance/policy/policy_decision_spec/checks"
     ]
   ]},
  # Shared fragments the specs nest.
  {:artifact_fragments,
   [
     paths: [
       "orbital/governance/artifact_fragments"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/governance/authority_context/context_spec",
       "orbital/governance/maneuver_review/recommendation_spec",
       "orbital/governance/maneuver_review/report_spec",
       "orbital/governance/policy/approval_requirement_spec",
       "orbital/governance/policy/policy_bundle_spec",
       "orbital/governance/policy/policy_decision_spec"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/governance/artifact_catalog"
     ]
   ]},
  # Policy export mix task.
  {:tasks,
   [
     paths: [
       "mix"
     ]
   ]}
]
