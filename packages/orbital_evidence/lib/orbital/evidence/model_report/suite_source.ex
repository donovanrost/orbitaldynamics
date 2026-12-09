defmodule Orbital.Evidence.ModelReport.SuiteSource do
  @moduledoc "Summarize measured numerical checks from a verified standard suite."
  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.{StandardSuite, ModelReport.FixtureSummary}

  def check(field, actual, expected, bound) do
    error = abs(actual - expected)

    %{
      "field" => field,
      "observed" => actual,
      "expected" => expected,
      "error" => error,
      "tolerance" => bound,
      "status" => if(error <= bound, do: "pass", else: "fail")
    }
  end

  def source(id, model, regime, checks, suite, inputs, reference, tolerances, level) do
    counts = Enum.frequencies_by(checks, & &1["status"])

    native = %{
      "schema_contract" => "validation_reference_report.v1",
      "model_id" => model,
      "fixture_id" => id,
      "validation_level" => level,
      "status_counts" => counts,
      "status" => if(counts["fail"], do: "fail", else: "pass"),
      "checks" => checks,
      "claim_boundary" => [regime],
      "bundle_identity" => %{
        "manifest_sha256" => suite.descriptor.sha256,
        "source_identity_sha256" => Encoding.content_digest(inputs),
        "result_sha256" => Encoding.content_digest(reference)
      }
    }

    {:ok, summary} = FixtureSummary.from_native(native)

    {id,
     %{
       "kind" => "external_fixture",
       "scope" => regime,
       "artifact" => Map.put(summary, "model_id", model),
       "reference_tool" => %{
         "name" => suite.descriptor.provenance["upstream"],
         "version" => suite.descriptor.version
       },
       "dataset" => StandardSuite.reference(suite),
       "tolerances" => tolerances
     }, %{id => [model]}}
  end
end
