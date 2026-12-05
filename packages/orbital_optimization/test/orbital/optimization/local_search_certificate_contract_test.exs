defmodule Orbital.Optimization.LocalSearchCertificateContractTest do
  @moduledoc """
  `local_search_optimization_certificate.v1` spec against the recorded outcomes of the
  hand-written contract it replaced (C5a). The base certificate is built by the producer
  (`refactor/scripts/C5a/local_search_bases.exs` builds the same one when recording).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence
  alias Orbital.Optimization.LocalSearchCertificate
  alias Orbital.Optimization.LocalSearchCertificate.Spec

  @name "local_search_optimization_certificate.v1"
  @fixtures Path.expand("../../fixtures/equivalence", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]
  @ids [
    "certificate:seed",
    "certificate:x:decrease",
    "certificate:x:increase",
    "certificate:y:increase"
  ]

  defp certificate do
    evidence =
      Map.new(@ids, fn id ->
        {id,
         %{
           "id" => "source:#{id}",
           "revision" => "revision:1",
           "payload" => %{"quality" => "accepted", "candidate_id" => id}
         }}
      end)

    evaluator = fn parameters, _evidence ->
      eligible = parameters["x"] > 0

      %{
        "score_terms" => %{
          "parameter_value" => parameters["x"] + parameters["y"],
          "source_quality" => 0
        },
        "eligible" => eligible,
        "rejection_reasons" => if(eligible, do: [], else: ["x_must_be_positive"])
      }
    end

    LocalSearchCertificate.build(%{"x" => 1, "y" => 0}, evidence, evaluator,
      steps: %{"y" => 1, "x" => 1},
      bounds: %{"y" => {0, 2}, "x" => {0, 2}},
      id_prefix: "certificate"
    )
  end

  test "a built certificate validates through the catalogue" do
    assert_valid_artifact(certificate(), contract: @name)
  end

  test "a broken certificate is invalid" do
    refute valid_artifact?(Map.put(certificate(), "evaluated_count", 99), contract: @name)
    refute valid_artifact?(Map.delete(certificate(), "evaluations"), contract: @name)
  end

  test "validator agrees with the recorded hand-written validator" do
    corpus = Equivalence.corpus(Spec, [certificate()])
    new = Equivalence.outcomes(corpus, Equivalence.contract_issues(Spec, @name))
    old = @fixtures |> Path.join("#{@name}.json") |> Equivalence.read_snapshot!()
    report = Equivalence.compare(old, new, allow: @allow)

    assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
    assert report.total > 100
    assert new["base:0"]["accept"] and old["base:0"]["accept"]
  end
end
