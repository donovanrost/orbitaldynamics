defmodule Orbital.Evidence.GpScreeningTest do
  use ExUnit.Case, async: true
  alias Orbital.{Ccsds, Conjunction, Sgp4}
  alias Conjunction.Screening
  alias Orbital.OrbitData.Catalog
  alias Orbital.Foundation.{Epoch, Vector3}

  @fixtures Path.expand("../../orbital_conjunction/test/fixtures", __DIR__)
  @gp Path.expand("../../orbital_orbit_data/test/fixtures/gp", __DIR__)
  test "a catalog supplies propagated TEME states and a calibrated secondary assumption at TCA" do
    {_, template} =
      Path.join(@fixtures, "cara/messages.json.gz")
      |> File.read!()
      |> :zlib.gunzip()
      |> JSON.decode!()
      |> Enum.min()

    {:ok, cdm} = Ccsds.Cdm.decode(template)
    {:ok, tca} = Ccsds.Cdm.tca(cdm)
    [a, b] = String.split(template, ~r/(?=^OBJECT\s*=\s*OBJECT2)/m, parts: 2)
    # Replace the secondary's supplied covariance with the recognized default.
    marker = (10 * 6_378_137.0) ** 2

    b =
      Regex.replace(~r/^(CR_R|CT_T|CN_N)\s*=.*$/m, b, fn _, key -> "#{key} = #{marker} [m**2]" end)

    {:ok, policy} =
      Path.join(@fixtures, "example_screening_policy.json")
      |> File.read!()
      |> JSON.decode!()
      |> Screening.Policy.parse()

    {:ok, rule} =
      Catalog.CovariancePolicy.parse(%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v2"})

    for fmt <- ~w(json kvn) do
      {bytes, d} = feed(fmt, Epoch.add(tca, -86400))

      assert {:ok, s} =
               Catalog.ingest([{"gp", bytes, Map.put(d, :namespace, "SATCAT")}],
                 source: "synthetic"
               )

      {:ok, secondary} = Catalog.fetch(s, {"SATCAT", 2017})

      assert {:assumed, %{query_epoch: ^tca, day_bin: 1} = evidence} =
               binding = Catalog.covariance(secondary, rule, tca)

      opts = [
        source: "synthetic",
        analysis_epoch: tca,
        assumed_covariance: %{{"sample", 1} => binding}
      ]

      assert {:ok, run} = Screening.run([{"sample", a <> b}], policy, opts)
      update = hd(hd(run.report["events"])["updates"])
      assert "assumed_covariance" in update["flags"]
      stored = List.last(update["objects"])["covariance"]["evidence"]
      assert stored["model_version"] == 2
      assert stored["model_digest"] == Orbital.Astro.AssumedCovariance.bundled().digest
      assert is_number(update["recomputed"]["probability"])

      [p, q] =
        for id <- [20580, 2017] do
          {:ok, %{orbit: {:sgp4, el}}} = Catalog.fetch(s, {"SATCAT", id})
          {:ok, m} = Sgp4.init(el)
          {:ok, state} = Sgp4.state_at(m, tca)
          state
        end

      cov = {:rtn, evidence.matrix_km2}
      assert {:ok, %{probability: pc} = assessment} = Conjunction.assess(p, cov, q, cov, 0.01)
      assert pc >= 0 and pc <= 1
      dr = Vector3.subtract(p.position_km, q.position_km)
      dv = Vector3.subtract(p.velocity_km_s, q.velocity_km_s)
      speed = Vector3.norm(dv)
      assert_in_delta assessment.relative_speed_km_s, speed, 1.0e-12
      {x, y} = assessment.miss_km

      assert_in_delta :math.sqrt(x * x + y * y),
                      Vector3.norm(Vector3.cross(dr, dv)) / speed,
                      1.0e-9
    end
  end

  # Synthetic pair at the workbook's IDs and epoch, within the calibration envelope.
  defp feed(fmt, epoch) do
    input = File.read!(Path.join(@gp, "verification." <> fmt))
    epoch = Ccsds.Epoch.format(epoch) |> String.trim_trailing("Z")

    if fmt == "json" do
      r = hd(JSON.decode!(input))

      base = %{
        r
        | "MEAN_MOTION" => 15.3,
          "ECCENTRICITY" => 0.001,
          "INCLINATION" => 90,
          "EPOCH" => epoch
      }

      rows =
        for {n, angle} <- [{20580, 10}, {2017, 11}],
            do: %{base | "NORAD_CAT_ID" => n, "MEAN_ANOMALY" => angle, "OBJECT_ID" => "TEST-#{n}"}

      {JSON.encode!(rows), %{format: :gp_json}}
    else
      one = hd(String.split(input, "\n\nCCSDS_OMM_VERS"))

      bytes =
        for {n, angle} <- [{20580, 10}, {2017, 11}], into: "" do
          Enum.reduce(
            [
              {"MEAN_MOTION", 15.3},
              {"ECCENTRICITY", ".001"},
              {"INCLINATION", 90},
              {"EPOCH", epoch},
              {"NORAD_CAT_ID", n},
              {"MEAN_ANOMALY", angle},
              {"OBJECT_ID", "TEST-#{n}"}
            ],
            one,
            fn {k, v}, acc ->
              String.replace(acc, Regex.compile!("^#{k}\\s*=.*$", "m"), "#{k} = #{v}")
            end
          ) <> "\n"
        end

      {bytes, %{format: :omm, options: [profile: :gp_producer]}}
    end
  end
end
