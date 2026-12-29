defmodule Orbital.Optimization.LocalSearchCertificateContractTest do
  @moduledoc """
  `local_search_optimization_certificate.v1` spec. The base certificate is built by the
  producer.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Optimization.LocalSearchCertificate
  alias Orbital.Optimization.LocalSearchCertificate.Spec

  @name "local_search_optimization_certificate.v1"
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

  test "complete deterministic output matches the frozen producer" do
    assert Base.encode16(
             :crypto.hash(:sha256, :erlang.term_to_binary(certificate(), [:deterministic]))
           ) == "AE4A649AF826E58B03BB7321389D1386C6622B70761DDAE4B1EE1B61E3D29E89"
  end

  test "a built certificate validates through the catalogue" do
    assert_valid_artifact(certificate(), contract: @name)
  end

  test "a broken certificate is invalid" do
    refute valid_artifact?(Map.put(certificate(), "evaluated_count", 99), contract: @name)
    refute valid_artifact?(Map.delete(certificate(), "evaluations"), contract: @name)
  end

  test "every single-field breakage of a built certificate is rejected" do
    result = Mutations.check(Spec, certificate())
    assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
    assert result.total > 20
  end
end
