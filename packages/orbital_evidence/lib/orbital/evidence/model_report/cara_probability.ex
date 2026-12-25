defmodule Orbital.Evidence.ModelReport.CaraProbability do
  @moduledoc "Measured circular collision probabilities from the pinned CARA CDMs and Alfano vectors."
  alias Orbital.Evidence.{StandardSuite, ModelReport.SuiteSource}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  @model "conjunction.collision_probability_2d"
  @bound 1.0e-6

  def sources do
    suite = StandardSuite.load!("cara")
    [cdms(suite), alfano(suite), sweep(suite) | diagnostics(suite)]
  end

  defp diagnostics(suite) do
    rows = JSON.decode!(suite.members["offset_variation.json"])["cases"]
    messages = JSON.decode!(:zlib.gunzip(suite.members["messages.json.gz"]))
    workbook = Enum.filter(rows, &Map.has_key?(messages, &1["id"]))

    refs = JSON.decode!(suite.members["pc3d.json"])["cases"]

    workbook_results =
      for {row, i} <- Enum.with_index(workbook) do
        {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages[row["id"]], profile: :producer)

        {:ok, result} =
          Orbital.Conjunction.Cdm.assess(msg,
            radius_km: row["radius_km"],
            offset_variation: true,
            pc3d: true
          )

        {SuiteSource.check(
           "cdm.#{i}.variation",
           result.offset_variation.metric,
           row["metric"],
           0.001
         ), check_count(row["id"], result.pc3d, refs[row["id"]]), {row["id"], {:ok, result}}}
      end

    variation = Enum.map(workbook_results, &elem(&1, 0))
    counts = Enum.map(workbook_results, &elem(&1, 1))
    encounters = Map.new(workbook_results, &elem(&1, 2))

    alfano =
      for row <- rows, String.starts_with?(row["id"], "Spreadsheet") do
        id = row["id"]
        ref = refs[id]
        half = ref["half_s"]

        [p, s] =
          Enum.map(row["objects"], fn o ->
            [x, y, z, u, v, w] = o["state"]
            StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(0), Frame.gcrf())
          end)

        [a, b] = ref["covariances"]

        result =
          Orbital.Conjunction.Pc3D.evaluate(
            p,
            {:inertial, a},
            s,
            {:inertial, b},
            row["radius_km"],
            {-half, half}
          )

        check_count(id, result, ref)
      end

    expected = [0.999, 0.999, 0.091, 0.00573, 0.999]
    omitron = rows |> Enum.filter(&String.starts_with?(&1["id"], "Omitron")) |> Enum.take(5)

    maxima =
      for {row, ref} <- Enum.zip(omitron, expected) do
        {:ok, result} = encounter(row, max_probability: true)

        SuiteSource.check(
          row["id"] <> ".relative_maximum",
          result.max_probability.probability / ref,
          1.0,
          0.005
        )
      end

    [
      duration(suite, rows, encounters),
      SuiteSource.source(
        "cara.nc3d_workbook",
        "conjunction.pc3d",
        "Expected collision counts on 53 published CDMs.",
        counts,
        suite,
        %{"relative_count" => 0.001},
        "validated"
      ),
      SuiteSource.source(
        "cara.nc3d_alfano",
        "conjunction.pc3d",
        "Twelve Alfano encounters with published time limits, including identical velocities.",
        alfano,
        suite,
        %{"relative_count" => 0.001},
        "validated"
      ),
      SuiteSource.source(
        "cara.dilution_maximum",
        "conjunction.max_probability_scaling",
        "Five published Omitron common-scale dilution maxima.",
        maxima,
        suite,
        %{"relative_maximum" => 0.005},
        "validated"
      ),
      SuiteSource.source(
        "cara.offset_variation",
        "conjunction.pc2d_offset_variation",
        "Independent Cartesian propagation and disc quadrature on 53 CARA CDMs.",
        variation,
        suite,
        %{"absolute_variation" => 0.001},
        "validated"
      )
    ]
  end

  defp check_count(id, %{status: :converged, nc: nc}, ref),
    do: SuiteSource.check(id <> ".relative_count", nc / ref["nc"], 1.0, 0.001)

  defp cdms(suite) do
    messages =
      Map.fetch!(suite.members, "messages.json.gz") |> :zlib.gunzip() |> JSON.decode!()

    rows = JSON.decode!(suite.members["cdms.json"])

    checks =
      for {row, i} <- Enum.with_index(rows) do
        {:ok, msg} = Orbital.Ccsds.Cdm.decode(Map.fetch!(messages, row["id"]), profile: :producer)
        {:ok, result} = Orbital.Conjunction.Cdm.assess(msg, radius_km: row["radius_km"])
        compare("cdm.#{i}.relative_error", row, result)
      end

    source(
      "cara.pc_test_case_cdms",
      "53 published conjunction data messages with independently tabulated hard-body radii and two-dimensional probabilities.",
      checks,
      suite
    )
  end

  defp alfano(suite) do
    rows = JSON.decode!(suite.members["alfano.json"])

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
      suite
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

  defp source(id, regime, checks, suite) do
    SuiteSource.source(
      id,
      @model,
      regime,
      checks,
      suite,
      %{"relative_probability" => @bound},
      "validated"
    )
  end

  defp encounter(row, opts) do
    [{p, a}, {s, b}] =
      Enum.map(row["objects"], fn obj ->
        [x, y, z, u, v, w] = obj["state"]

        {StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(0), Frame.gcrf()),
         {:inertial, obj["covariance"]}}
      end)

    Orbital.Conjunction.assess(p, a, s, b, row["radius_km"], opts)
  end

  defp assess(%{"primary" => p, "secondary" => s}, radius) do
    {:ok, result} =
      Orbital.Conjunction.assess(
        state(p),
        {:inertial, p["covariance"]},
        state(s),
        {:inertial, s["covariance"]},
        radius
      )

    result
  end

  defp exact(field, actual, expected) do
    %{
      "field" => field,
      "observed" => actual,
      "expected" => expected,
      "tolerance" => "exact",
      "status" => if(actual == expected, do: "pass", else: "fail")
    }
  end

  defp sweep(suite) do
    truth = Orbital.Evidence.Truth.load!("truth.probability")
    digest = Orbital.Artifact.Dataset.Bundle.input_digest!(truth, "omitron.json")
    bytes = suite.members["omitron.json"]
    ^digest = Orbital.Artifact.Encoding.sha256_hex(bytes)
    [single, sweep, npd] = JSON.decode!(bytes)
    [one, many] = JSON.decode!(truth.members["golden.json"])["omitron"]

    rows =
      for {label, row, values} <- [{"Omitron 1", single, one}, {"Sweep", sweep, many}],
          reduce: [] do
        acc ->
          true =
            length(row["radii_km"]) == length(values) and
              length(values) == length(row["probabilities"])

          acc ++
            Enum.map(Enum.zip([row["radii_km"], row["probabilities"], values]), fn {r, pc, ref} ->
              {assess(row, r).probability,
               %{
                 "case" => label,
                 "radius_km" => r,
                 "published" => pc,
                 "independent" => ref,
                 "relative_spread" => if(ref != 0, do: abs(pc / ref - 1))
               }}
            end)
      end

    checks =
      for {{actual, row}, i} <- Enum.with_index(rows) do
        if row["radius_km"] == 0 do
          exact("zero_radius", actual, 0.0)
        else
          SuiteSource.check("pc.#{i}.relative", actual / row["independent"], 1.0, 2.0e-8)
        end
      end

    [radius] = npd["radii_km"]
    result = assess(npd, radius)

    checks =
      checks ++
        [
          exact("remediated_probability", result.probability, 0.0),
          exact("remediated", result.remediated?, true),
          exact("combined_npd", result.npd.combined, true)
        ]

    params = %{
      "omitron_km" => single["radii_km"],
      "sweep_km" => sweep["radii_km"],
      "npd_km" => radius
    }

    {id, source, links} =
      SuiteSource.scoped(
        "cara.pc_circle_sweep",
        @model <> ".pc_circle_sweep",
        "Omitron circular radii and combined covariance remediation.",
        checks,
        suite,
        params
      )

    artifact =
      Map.merge(source["artifact"], %{
        "reference_spread" => Enum.map(rows, &elem(&1, 1)),
        "integral_dataset" => StandardSuite.reference(truth)
      })

    {id, Map.put(source, "artifact", artifact), links}
  end

  defp duration(suite, rows, encounters) do
    published = JSON.decode!(suite.members["duration.json"])

    endpoints =
      for {row, i} <- Enum.with_index(published),
          [r] = row["radii_km"],
          {a, b} = assess(row, r).coppola_bounds_s,
          [lo, hi] = row["bounds_s"],
          {name, value, ref} <- [{"start", a, lo}, {"end", b, hi}] do
        SuiteSource.check("duration.#{i}.#{name}_relative", value / ref, 1.0, 5.0e-8)
      end

    widths =
      for {row, i} <- Enum.with_index(rows) do
        result = Map.get_lazy(encounters, row["id"], fn -> encounter(row, []) end)

        case {result, row["reason"]} do
          {{:ok, %{coppola_bounds_s: {lo, hi}}}, nil} ->
            width = max(max(abs(lo), abs(hi)), hi - lo)
            SuiteSource.check("window.#{i}.relative", width / row["half_width_s"], 1.0, 4.0e-10)

          {outcome, reason} ->
            actual =
              case outcome do
                {:error, r} -> Atom.to_string(r)
                {:ok, %{coppola_bounds_s: :unavailable}} -> "coppola_bounds_unavailable"
                _ -> "available"
              end

            exact("window.#{i}.undefined", actual, reason || "available")
        end
      end

    params = %{
      "gamma" => 1.0e-16,
      "endpoint_radii_km" => Enum.flat_map(published, & &1["radii_km"]),
      "variation_cases" => length(rows),
      "defined_widths" => Enum.count(rows, &is_number(&1["half_width_s"]))
    }

    SuiteSource.scoped(
      "cara.linear_conj_duration",
      "conjunction.encounter_duration",
      "Linear interval endpoints and symmetric window widths.",
      endpoints ++ widths,
      suite,
      params
    )
  end
end
