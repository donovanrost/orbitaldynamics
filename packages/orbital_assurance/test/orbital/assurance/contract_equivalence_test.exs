defmodule Orbital.Assurance.ContractEquivalenceTest do
  @moduledoc """
  Spec validators against the recorded outcomes of the hand-written validators they replaced
  (C5a). The corpus is the recorded base artifacts plus generated mutations; tightening is
  allowed for mutations only, and every base artifact the old validator accepted must stay
  valid. See `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence

  @fixtures Path.expand("../../fixtures/equivalence", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  for {name, spec} <- [
        {"validation_record.v1", Orbital.Assurance.ModelValidation.RecordSpec},
        {"validation_tolerance_policy.v1", Orbital.Assurance.ModelValidation.TolerancePolicySpec},
        {"model_acceptance_report.v1", Orbital.Assurance.Validation.ModelAcceptanceReportSpec},
        {"validation_safety_case_summary.v2", Orbital.Assurance.Validation.SafetyCaseSummarySpec}
      ] do
    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)

      artifacts =
        @fixtures |> Path.join("#{name}.artifacts.json") |> File.read!() |> JSON.decode!()

      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "base artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end

    test "#{name}: accepted real artifacts validate through the catalogue" do
      name = unquote(name)

      artifacts =
        @fixtures |> Path.join("#{name}.artifacts.json") |> File.read!() |> JSON.decode!()

      valid = Enum.filter(artifacts, &(unquote(spec).issues(&1, "$") == []))
      assert valid != []
      for artifact <- valid, do: assert_valid_artifact(artifact, contract: name)
    end
  end
end
