defmodule Orbital.Evidence.ModelReport.CaraProbability do
  @moduledoc "Measured circular collision probabilities from the pinned CARA CDMs and Alfano vectors."
  alias Orbital.Evidence.{StandardSuite, ModelReport.SuiteSource}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  @model "conjunction.collision_probability_2d"
  @bound 1.0e-6

  def sources do
    suite = StandardSuite.load!("cara")
    [cdms(suite), alfano(suite) | diagnostics(suite)]
  end

  defp diagnostics(suite) do
    rows = JSON.decode!(suite.members["offset_variation.json"])["cases"]
    messages = JSON.decode!(:zlib.gunzip(suite.members["messages.json.gz"]))
    workbook = Enum.filter(rows, &Map.has_key?(messages, &1["id"]))

    refs = JSON.decode!(suite.members["pc3d.json"])["cases"]

    {variation, counts} =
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
         ), check_count(row["id"], result.pc3d, refs[row["id"]])}
      end
      |> Enum.unzip()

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
        [{p, a}, {s, b}] =
          Enum.map(row["objects"], fn obj ->
            [x, y, z, u, v, w] = obj["state"]

            {StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(0), Frame.gcrf()),
             {:inertial, obj["covariance"]}}
          end)

        {:ok, result} =
          Orbital.Conjunction.assess(p, a, s, b, row["radius_km"], max_probability: true)

        SuiteSource.check(
          row["id"] <> ".relative_maximum",
          result.max_probability.probability / ref,
          1.0,
          0.005
        )
      end

    [
      SuiteSource.source(
        "cara.nc3d_workbook",
        "conjunction.pc3d",
        "Expected collision counts on 53 published CDMs.",
        counts,
        suite,
        messages,
        refs,
        %{"relative_count" => 0.001},
        "validated"
      ),
      SuiteSource.source(
        "cara.nc3d_alfano",
        "conjunction.pc3d",
        "Twelve Alfano encounters with published time limits, including identical velocities.",
        alfano,
        suite,
        Enum.filter(rows, &String.starts_with?(&1["id"], "Spreadsheet")),
        refs,
        %{"relative_count" => 0.001},
        "validated"
      ),
      SuiteSource.source(
        "cara.dilution_maximum",
        "conjunction.max_probability_scaling",
        "Five published Omitron common-scale dilution maxima.",
        maxima,
        suite,
        omitron,
        expected,
        %{"relative_maximum" => 0.005},
        "validated"
      ),
      SuiteSource.source(
        "cara.offset_variation",
        "conjunction.pc2d_offset_variation",
        "Independent Cartesian propagation and disc quadrature on 53 CARA CDMs.",
        variation,
        suite,
        messages,
        workbook,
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
      suite,
      messages,
      rows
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
      suite,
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

  defp source(id, regime, checks, suite, inputs, reference) do
    SuiteSource.source(
      id,
      @model,
      regime,
      checks,
      suite,
      inputs,
      reference,
      %{"relative_probability" => @bound},
      "validated"
    )
  end
end
