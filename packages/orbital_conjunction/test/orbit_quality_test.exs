defmodule Orbital.Conjunction.OrbitQualityTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.Screening
  alias Screening.{OrbitQuality, Policy, ReportSpec}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  @checks Map.new(
            ~w(geopotential_order ballistic_coefficient srp_coefficient od_span_bounds),
            &{&1, "warn"}
          )
  @inputs %{
    "EPHEMERIS_NAME" => "NONE",
    "GRAVITY_MODEL" => "EGM-96: 36D 36O",
    "eccentricity" => 0.25,
    "period_min" => 400,
    "perigee_km" => 600,
    "SEDR" => 0.0006,
    "ACTUAL_OD_SPAN" => 18,
    "CD_AREA_OVER_MASS" => 0.01,
    "CR_AREA_OVER_MASS" => 0.01
  }
  defp check(name, changes, type \\ "DEBRIS", action \\ "warn") do
    OrbitQuality.evaluate(Map.merge(@inputs, changes), "cara", type, %{name => action})[name]
  end

  test "osculating circular, eccentric and near-geosynchronous examples at perigee" do
    for {radius, speed, e, t} <- [
          {7000, 7.546053290107541, 0, 97.14194396143358},
          {7000, 9.241990066306839, 0.5, 274.75890925109314},
          {42164, 3.074666284127684, 0, 1436.0595091763046}
        ] do
      state = StateVector.new!({radius, 0, 0}, {0, speed, 0}, Epoch.new!(0, :tai), Frame.gcrf())
      result = OrbitQuality.elements({:ok, state})
      assert_in_delta result["perigee_km"], radius - 6378.137, 1.0e-9
      assert_in_delta result["period_min"], t, 1.0e-9
      assert_in_delta result["eccentricity"], e, 1.0e-14

      assert OrbitQuality.elements({:ok, %{state | velocity_km_s: {0, 20, 0}}})["state_error"] ==
               "non_elliptic"
    end
  end

  test "P-1 lower-inclusive height and eccentricity bands require both degree and order" do
    for {p, low, high} <- [
          {0, 36, 36},
          {499.9, 36, 36},
          {500, 36, 24},
          {899.9, 36, 24},
          {900, 24, 24},
          {999.9, 24, 24},
          {1000, 24, 18},
          {1999.9, 24, 18},
          {2000, 12, 12},
          {9999.9, 12, 12},
          {10000, 8, 8},
          {120_000, 8, 8}
        ],
        {e, n} <- [{0.25, low}, {0.250001, high}],
        {d, o, expected} <- [{n, n, "passed"}, {n - 1, n, "failed"}, {n, n - 1, "failed"}] do
      row =
        check("geopotential_order", %{
          "perigee_km" => p,
          "eccentricity" => e,
          "GRAVITY_MODEL" => "model: #{d}D #{o}O"
        })

      assert row["minimum"] == n and row["status"] == expected
    end

    assert check("geopotential_order", %{"perigee_km" => -1})["reason"] == "outside_table"
  end

  test "P-2 magnitude limits, including revised low-EDR debris drag" do
    for {type, drag, srp} <- [
          {"PAYLOAD", 0.1, 0.1},
          {"ROCKET BODY", 0.2, 0.2},
          {"DEBRIS", 10, 1},
          {"UNKNOWN", 10, 1}
        ],
        {name, key, limit} <- [
          {"ballistic_coefficient", "CD_AREA_OVER_MASS", drag},
          {"srp_coefficient", "CR_AREA_OVER_MASS", srp}
        ],
        edr <- [-0.0006, 0.0006001],
        {v, status} <- [
          {0.00099, "failed"},
          {0.001, "passed"},
          {-limit, "passed"},
          {limit + 0.001, "failed"}
        ] do
      assert check(name, %{key => v, "SEDR" => edr}, type)["status"] == status
    end

    for {v, status} <- [{0, "passed"}, {0.001, "failed"}] do
      assert check("ballistic_coefficient", %{"SEDR" => 1.0e-7, "CD_AREA_OVER_MASS" => v})[
               "status"
             ] == status
    end
  end

  test "P-3 and Figure P-4 upper-inclusive bins and inclusive fit bounds" do
    for {v, lo, hi} <- [
          {0, 14, 17.929},
          {1.0e-7, 14, 17.929},
          {1.01e-7, 3.5, 18},
          {0.0006, 3.5, 18},
          {0.001, 1.5, 17},
          {0.0015, 1.5, 15},
          {0.002, 1.5, 14},
          {0.003, 1.5, 12},
          {0.006, 1.25, 11},
          {0.009, 1.25, 10},
          {0.015, 1.25, 8},
          {0.05, 1.25, 8},
          {0.050001, 1.25, 7}
        ],
        {span, status} <- [
          {lo - 0.01, "failed"},
          {lo, "passed"},
          {hi, "passed"},
          {hi + 0.01, "failed"}
        ] do
      row = check("od_span_bounds", %{"SEDR" => -v, "ACTUAL_OD_SPAN" => span})
      assert row["minimum"] == lo
      assert_in_delta row["maximum"], hi, 1.0e-12
      assert row["status"] == status
    end

    assert check("od_span_bounds", %{"eccentricity" => 0.26, "period_min" => 1800})["maximum"] ==
             30

    assert check("od_span_bounds", %{"eccentricity" => nil, "period_min" => nil, "SEDR" => 0.001})[
             "maximum"
           ] == 17
  end

  test "applicability takes precedence and missing actions apply per required input" do
    for {profile, eph} <- [{nil, "NONE"}, {"cara", "operator"}] do
      rows = OrbitQuality.evaluate(%{"EPHEMERIS_NAME" => eph}, profile, nil, @checks)
      assert Enum.all?(rows, fn {_, r} -> r["status"] == "not_applicable" end)
    end

    for {action, status} <- [
          {"warn", "not_evaluated"},
          {"fail", "failed"},
          {"not_applicable", "not_applicable"}
        ],
        {name, changes, type} <- [
          {"geopotential_order", %{"GRAVITY_MODEL" => "unknown"}, nil},
          {"geopotential_order", %{"perigee_km" => nil}, nil},
          {"ballistic_coefficient", %{"CD_AREA_OVER_MASS" => nil}, "PAYLOAD"},
          {"srp_coefficient", %{"CR_AREA_OVER_MASS" => nil}, "PAYLOAD"},
          {"ballistic_coefficient", %{}, "OTHER"},
          {"srp_coefficient", %{}, nil},
          {"ballistic_coefficient", %{"SEDR" => nil}, "PAYLOAD"},
          {"srp_coefficient", %{"SEDR" => nil}, "DEBRIS"},
          {"od_span_bounds", %{"SEDR" => nil}, nil},
          {"od_span_bounds", %{"ACTUAL_OD_SPAN" => nil}, nil},
          {"od_span_bounds", %{"eccentricity" => nil}, nil},
          {"od_span_bounds", %{"SEDR" => 0, "period_min" => nil}, nil}
        ] do
      row = check(name, changes, type, action)
      assert row["status"] == status and is_binary(row["reason"])
    end
  end

  test "independent ODQA test CDM, signed deviations, state isolation and decisions without radius" do
    fields =
      JSON.decode!(File.read!("test/fixtures/example_screening_policy.json"))
      |> Map.put("orbit_quality", %{"edition" => "cara_rev2", "checks" => @checks})
      |> Map.put("radius_sources", [])

    {:ok, p} = Policy.parse(fields)

    bytes =
      File.read!("test/fixtures/cara/odqa.kvn")
      |> String.replace("EPHEMERIS_NAME", "OBJECT_TYPE = DEBRIS\nEPHEMERIS_NAME")
      |> String.replace("0.340000000 ", "-0.340000000 ")

    {:ok, r} =
      Screening.run([{"example", bytes}], p,
        source: "ODQA",
        analysis_epoch: Epoch.new!(0, :tai),
        cdm_profile: :producer
      )

    assert {:ok, _} = ReportSpec.validate(r.report)
    u = hd(hd(r.report["events"])["updates"])
    assert u["recomputed"]["error"] == "missing_radius"
    [_, b] = u["objects"]

    # Wire decoding enforces matching frames. Exercise independent failures at the decoded boundary.
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes, profile: :producer)
    {first, second} = msg.objects
    first = %{first | metadata: Map.put(first.metadata, "REF_FRAME", "ITRF"), covariance: nil}

    partial =
      Screening.Assessment.build(
        "example",
        %{msg | objects: {first, second}},
        0,
        0,
        0,
        fields,
        nil
      )

    [a, other] = partial["objects"]
    assert other["orbit_quality_inputs"] == b["orbit_quality_inputs"]
    assert a["checks"]["position_covariance_present"]["status"] == "failed"
    assert a["checks"]["geopotential_order"]["reason"] == "state_unavailable"
    assert b["orbit_quality_inputs"]["CD_AREA_OVER_MASS"] == -0.34
    assert [%{"interpretation" => "kept_signed"}] = b["orbit_quality_inputs"]["source_deviations"]
    for name <- Map.keys(@checks), do: assert(b["checks"][name]["status"] == "passed")

    for {name, key, value, status} <- [
          {"geopotential_order", "GRAVITY_MODEL", "EGM_96: 24D 24O", "failed"},
          {"ballistic_coefficient", "CD_AREA_OVER_MASS", 1.001, "passed"},
          {"srp_coefficient", "CR_AREA_OVER_MASS", 1.001, "failed"},
          {"od_span_bounds", "ACTUAL_OD_SPAN", 27.0015, "failed"}
        ] do
      i = Map.put(b["orbit_quality_inputs"], key, value)
      assert OrbitQuality.evaluate(i, "sds_annex_c", "DEBRIS", @checks)[name]["status"] == status
    end

    for value <- [1.001, 10.001] do
      i =
        Map.merge(b["orbit_quality_inputs"], %{
          "SEDR" => 0.0011,
          "CD_AREA_OVER_MASS" => value,
          "CR_AREA_OVER_MASS" => value
        })

      rows = OrbitQuality.evaluate(i, "sds_annex_c", "DEBRIS", @checks)

      assert rows["ballistic_coefficient"]["status"] ==
               if(value > 10, do: "failed", else: "passed")

      assert rows["srp_coefficient"]["status"] == "failed"
    end

    bad = put_in(b, ["checks", "geopotential_order", "status"], "failed")

    refute ReportSpec.valid_update?(
             %{u | "objects" => [hd(u["objects"]), bad]},
             fields,
             hd(r.report["members"])
           )
  end

  test "policy rejects undeclared settings" do
    fields = JSON.decode!(File.read!("test/fixtures/example_screening_policy.json"))

    for config <- [
          nil,
          %{},
          %{"edition" => "other", "checks" => @checks},
          %{"edition" => "cara_rev2", "checks" => %{}},
          %{"edition" => "cara_rev2", "checks" => %{"x" => "warn"}},
          %{"edition" => "cara_rev2", "checks" => %{"od_span_bounds" => "pass"}}
        ] do
      assert {:error, :invalid_screening_policy} =
               Policy.parse(Map.put(fields, "orbit_quality", config))
    end

    for config <- [nil, %{}, %{"pc3d" => "always"}, %{"pc3d" => "off", "extra" => true}] do
      assert {:error, :invalid_screening_policy} =
               Policy.parse(Map.put(fields, "radius_sensitivity", config))
    end
  end
end
