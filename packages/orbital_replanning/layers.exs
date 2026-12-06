# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
  # Producers, row builders and helpers.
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
       "orbital/replanning/contracts"
     ]
   ]},
  # Spec check modules; they read the contract validators.
  {:spec_checks,
   [
     paths: [
       "orbital/replanning/branch_comparison_report_spec/checks",
       "orbital/replanning/plan_delta_spec/checks",
       "orbital/replanning/strategy_branch_spec/checks",
       "orbital/replanning/strategy_recommendation_spec/checks"
     ]
   ]},
  # Artifact specs.
  {:artifact_specs,
   [
     paths: [
       "orbital/replanning/branch_comparison_report_spec",
       "orbital/replanning/campaign_repair_spec",
       "orbital/replanning/campaign_strategy_spec",
       "orbital/replanning/candidate_refresh/invalidated_candidate_spec",
       "orbital/replanning/contracts/campaign_repair_spec/checks",
       "orbital/replanning/contracts/campaign_strategy_produced_surface_contracts",
       "orbital/replanning/contracts/campaign_strategy_spec/checks",
       "orbital/replanning/handoff_manifest/manifest_spec",
       "orbital/replanning/handoff_manifest/manifest_spec/checks",
       "orbital/replanning/operator_review/package_spec",
       "orbital/replanning/operator_review/package_spec/checks",
       "orbital/replanning/plan_delta_spec",
       "orbital/replanning/strategy_branch_spec",
       "orbital/replanning/strategy_recommendation_spec",
       "orbital/replanning/timeline_feedback/report_spec",
       "orbital/replanning/timeline_feedback/report_spec/checks"
     ]
   ]},
  # The package catalogue lists every contract module above.
  {:catalog,
   [
     paths: [
       "orbital/replanning/artifact_catalog"
     ]
   ]},
  # Mix tasks.
  {:tasks, [paths: ["mix"]]}
]
