defmodule Orbital.Evidence.ExternalTruth.CaraProbability do
  @moduledoc "Replay the pinned CARA CDM suite through the production decoder and collision assessment."
  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.ModelReport.FixtureSummary
  @fixture Path.expand("../../../../../orbital_conjunction/test/fixtures/cara", __DIR__)
  @id "cara.pc_test_case_cdms"
  @model "conjunction.collision_probability_2d"
  @bound 1.0e-6

  def source do
    messages =
      File.read!(Path.join(@fixture, "messages.json.gz")) |> :zlib.gunzip() |> JSON.decode!()

    cases = File.read!(Path.join(@fixture, "cdms.json")) |> JSON.decode!()
    hashes = File.read!(Path.join(@fixture, "sha256.json")) |> JSON.decode!()

    checks =
      for {row, i} <- Enum.with_index(cases) do
        {:ok, msg} = Orbital.Ccsds.Cdm.decode(Map.fetch!(messages, row["id"]))
        {:ok, result} = Orbital.Conjunction.Cdm.assess(msg, radius_km: row["radius_km"])
        relative = abs(result.probability / row["probability"] - 1)

        %{
          "field" => "cdm.#{i}.relative_error",
          "expected" => 0.0,
          "observed" => relative,
          "error" => relative,
          "status" => if(relative <= @bound, do: "pass", else: "fail"),
          "tolerance" => @bound
        }
      end

    counts = Enum.frequencies_by(checks, & &1["status"])

    regime =
      "53 published conjunction data messages with independently tabulated hard-body radii and two-dimensional probabilities."

    native = %{
      "schema_contract" => "validation_reference_report.v1",
      "model_id" => @model,
      "fixture_id" => @id,
      "validation_level" => "validated",
      "status_counts" => counts,
      "status" => if(counts["fail"], do: "fail", else: "pass"),
      "checks" => checks,
      "claim_boundary" => [regime],
      "bundle_identity" => %{
        "manifest_sha256" => Encoding.content_digest(hashes),
        "source_identity_sha256" => Encoding.content_digest(messages),
        "result_sha256" => Encoding.content_digest(cases)
      }
    }

    {:ok, summary} = FixtureSummary.from_native(native)

    {@id,
     %{
       "kind" => "external_fixture",
       "scope" => regime,
       "artifact" => summary,
       "reference_tool" => %{"name" => "NASA CARA Analysis Tools", "version" => "2026.12"},
       "tolerances" => %{"relative_probability" => @bound}
     }, %{@id => [@model]}}
  end
end
