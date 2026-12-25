defmodule Orbital.Evidence.ModelReport.SuiteSource do
  @moduledoc "Summarize measured numerical checks from a verified standard suite."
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

  def scoped(id, model, regime, checks, suite, parameters) do
    {id, entry, links} = source(id, model, regime, checks, suite, %{}, "validated")
    limits = Map.new(entry["artifact"]["groups"], fn {field, g} -> {field, g["tolerance"]} end)
    {id, Map.merge(entry, %{"parameters" => parameters, "tolerances" => limits}), links}
  end

  def source(id, model, regime, checks, suite, tolerances, level) do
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
      "dataset" => StandardSuite.reference(suite)
    }

    {:ok, summary} = FixtureSummary.from_native(native)

    {id,
     %{
       "kind" => "external_fixture",
       "scope" => regime,
       "artifact" => Map.put(summary, "model_id", model),
       "reference_tool" => %{
         "name" => hd(suite.descriptor.provenance["generator"]["tools"])["name"],
         "version" => hd(suite.descriptor.provenance["generator"]["tools"])["version"]
       },
       "dataset" => StandardSuite.reference(suite),
       "tolerances" => tolerances
     }, %{id => [model]}}
  end
end
