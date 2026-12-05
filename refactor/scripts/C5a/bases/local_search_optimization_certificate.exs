# Real local_search_optimization_certificate.v1 artifacts (study_results holds none), built with
# the producer. Evaluated by record.exs (BASES_EXS); the in-package test builds the same.
alias Orbital.Optimization.LocalSearchCertificate

ids = ["certificate:seed", "certificate:x:decrease", "certificate:x:increase", "certificate:y:increase"]

evidence =
  Map.new(ids, fn id ->
    {id, %{"id" => "source:#{id}", "revision" => "revision:1",
           "payload" => %{"quality" => "accepted", "candidate_id" => id}}}
  end)

evaluator = fn parameters, _evidence ->
  eligible = parameters["x"] > 0
  %{"score_terms" => %{"parameter_value" => parameters["x"] + parameters["y"], "source_quality" => 0},
    "eligible" => eligible, "rejection_reasons" => if(eligible, do: [], else: ["x_must_be_positive"])}
end

opts = [steps: %{"y" => 1, "x" => 1}, bounds: %{"y" => {0, 2}, "x" => {0, 2}}, id_prefix: "certificate"]
[LocalSearchCertificate.build(%{"x" => 1, "y" => 0}, evidence, evaluator, opts)]
