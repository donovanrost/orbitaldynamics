defmodule Orbital.Evidence.ModelReport.CaraProbability do
  @moduledoc "Measured circular collision probabilities from the pinned CARA CDMs and Alfano vectors."
  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.ModelReport.FixtureSummary
  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  @fixture Path.expand("../../../../../orbital_conjunction/test/fixtures/cara", __DIR__)
  @model "conjunction.collision_probability_2d"
  @bound 1.0e-6

  def sources do
    manifest = read("sha256.json") |> Encoding.content_digest()
    [cdms(manifest), alfano(manifest)]
  end

  defp cdms(manifest) do
    messages =
      File.read!(Path.join(@fixture, "messages.json.gz")) |> :zlib.gunzip() |> JSON.decode!()

    rows = read("cdms.json")

    checks =
      for {row, i} <- Enum.with_index(rows) do
        {:ok, msg} = Orbital.Ccsds.Cdm.decode(Map.fetch!(messages, row["id"]))
        {:ok, result} = Orbital.Conjunction.Cdm.assess(msg, radius_km: row["radius_km"])
        compare("cdm.#{i}.relative_error", row, result)
      end

    source(
      "cara.pc_test_case_cdms",
      "53 published conjunction data messages with independently tabulated hard-body radii and two-dimensional probabilities.",
      checks,
      manifest,
      messages,
      rows
    )
  end

  defp alfano(manifest) do
    rows = read("alfano.json")

    checks =
      for row <- rows do
        p = row["primary"]
        s = row["secondary"]

        result =
          Orbital.Conjunction.assess(
            state(p),
            {:inertial, p["covariance"]},
            state(s),
            {:inertial, s["covariance"]},
            row["radius_km"]
          )

        id = row["id"]

        if is_nil(row["probability"]) do
          observed =
            case result do
              {:error, reason} -> Atom.to_string(reason)
              {:ok, _} -> "returned_probability"
            end

          %{
            "field" => "alfano.#{id}.undefined",
            "expected" => "zero_relative_speed",
            "observed" => observed,
            "status" => if(observed == "zero_relative_speed", do: "pass", else: "fail"),
            "tolerance" => "exact"
          }
        else
          {:ok, assessment} = result
          compare("alfano.#{id}.relative_error", row, assessment)
        end
      end

    source(
      "cara.alfano_2009",
      "Eleven Alfano reference probabilities, including needle covariances, and the undefined zero-relative-speed encounter.",
      checks,
      manifest,
      Enum.map(rows, &Map.take(&1, ~w(id primary secondary radius_km))),
      Enum.map(rows, &Map.take(&1, ~w(id probability)))
    )
  end

  defp state(m),
    do:
      StateVector.new!(
        List.to_tuple(m["position"]),
        List.to_tuple(m["velocity"]),
        Epoch.new!(0),
        Frame.gcrf()
      )

  defp read(name), do: File.read!(Path.join(@fixture, name)) |> JSON.decode!()

  defp compare(field, row, result) do
    relative = abs(result.probability / row["probability"] - 1)

    %{
      "field" => field,
      "expected" => 0.0,
      "observed" => relative,
      "error" => relative,
      "status" => if(relative <= @bound, do: "pass", else: "fail"),
      "tolerance" => @bound
    }
  end

  defp source(id, regime, checks, manifest, inputs, reference) do
    counts = Enum.frequencies_by(checks, & &1["status"])

    native = %{
      "schema_contract" => "validation_reference_report.v1",
      "model_id" => @model,
      "fixture_id" => id,
      "validation_level" => "validated",
      "status_counts" => counts,
      "status" => if(counts["fail"], do: "fail", else: "pass"),
      "checks" => checks,
      "claim_boundary" => [regime],
      "bundle_identity" => %{
        "manifest_sha256" => manifest,
        "source_identity_sha256" => Encoding.content_digest(inputs),
        "result_sha256" => Encoding.content_digest(reference)
      }
    }

    {:ok, summary} = FixtureSummary.from_native(native)

    {id,
     %{
       "kind" => "external_fixture",
       "scope" => regime,
       "artifact" => summary,
       "reference_tool" => %{"name" => "NASA CARA Analysis Tools", "version" => "2026.12"},
       "tolerances" => %{"relative_probability" => @bound}
     }, %{id => [@model]}}
  end
end
