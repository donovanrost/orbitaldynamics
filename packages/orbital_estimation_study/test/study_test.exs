defmodule Orbital.EstimationStudyTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.Estimation.Evidence
  alias Orbital.Estimation.Evidence.{Columns, Product}
  alias Orbital.EstimationStudy
  alias Orbital.Studies.{Manifest.Kind, Runner, Study}
  alias Orbital.Foundation.{Frame, Epoch, Spacecraft, StateVector}
  alias Orbital.Astro.Scenario
  @fixtures Path.join(__DIR__, "fixtures")
  @manifest Path.join(@fixtures, "manifest.json")
  @reference Path.join(@fixtures, "reference/solution.json")

  @tag :tmp_dir
  test "a pinned fit publishes a reproducible estimate, diagnostics, OPM and propagation seed", %{
    tmp_dir: tmp
  } do
    path = Path.join(tmp, "solution.json")
    assert {:ok, summary} = Kind.dispatch(@manifest, output: path)
    assert {:ok, s} = Evidence.decode(File.read!(path))
    assert {:ok, ref} = Evidence.decode(File.read!(@reference))
    assert s["outcome"] == ref["outcome"]
    assert_close(s["joint_covariance"], ref["joint_covariance"])
    assert_close(s["statistics"], ref["statistics"])
    assert s["inputs"] == ref["inputs"]
    for {x, y} <- Enum.zip(s["state"], ref["state"]), do: assert_in_delta(x, y, 1.0e-8)

    assert {:ok, r} =
             Evidence.decode(File.read!(Path.join(tmp, s["references"]["residuals"] <> ".json")))

    assert s["references"]["residuals"] == Encoding.content_digest(r)
    assert Enum.sort(r["dictionaries"]["status"]) == ~w(accepted disabled edited)
    assert summary["solution_digest"] == Encoding.content_digest(s)
    white = accepted(r, "whitened")
    raw = accepted(r, "raw")
    [g] = s["statistics"]

    for {component, i} <- Enum.with_index(g["components"]) do
      xs = Enum.map(raw, &Enum.at(&1, i))
      ws = Enum.map(white, &Enum.at(&1, i))
      mean = Enum.sum(xs) / length(xs)
      assert_in_delta component["mean"], mean, 1.0e-12
      assert_in_delta component["population_sd"], rms(Enum.map(xs, &(&1 - mean))), 1.0e-12
      assert_in_delta component["rms"], rms(xs), 1.0e-12
      assert_in_delta component["whitened_rms"], rms(ws), 1.0e-12
    end

    last = List.last(s["convergence"])
    assert_in_delta last["cost"], sum_squares(List.flatten(white)) + last["prior_cost"], 1.0e-9

    for ext <- ["opm", "xml"] do
      {:ok, msg} =
        File.read!(Path.join(tmp, summary["solution_digest"] <> "." <> ext))
        |> Orbital.Ccsds.Opm.decode()

      [segment] = msg.segments

      assert_opm_precision(
        Enum.map(~w(X Y Z X_DOT Y_DOT Z_DOT), &segment.blocks.state[&1]),
        s["state"]
      )

      [cov] = segment.covariances
      assert_opm_precision(Tuple.to_list(cov.values), s["joint_covariance"]["lower"])
    end

    epoch = Epoch.new!(0, :utc)
    st = StateVector.new!({7100, 0, 0}, {0, 7, 0}, epoch, Frame.earth_inertial_j2000())

    study =
      Study.new!(:downstream, [
        Scenario.new!(:arc, Spacecraft.new!(:sc, 1), st, duration_s: 60, output_step_s: 60)
      ])

    assert {:error, _} = EstimationStudy.seed(study, path, String.duplicate("a", 64))
    assert {:ok, seeded} = EstimationStudy.seed(study, path, summary["solution_digest"])
    assert {:ok, result} = Runner.run(seeded)
    assert result.errors == []

    assert result.metadata.run["assumptions"]["study_metadata"]["od_solution_sha256"] ==
             summary["solution_digest"]

    assert {:ok, with_covariance} =
             EstimationStudy.seed(study, path, summary["solution_digest"],
               covariance: [
                 forces: [{Orbital.Astro.Propagators.Numerical.Gravity, [degree: 0]}],
                 margin_sigmas: 2
               ]
             )

    assert {:ok, uncertain} = Runner.run(with_covariance)
    assert uncertain.errors == []
    [arc] = Orbital.Studies.ResultArtifact.build(uncertain).trajectories
    [first, last] = arc.assumptions["covariances"]
    assert length(first["rtn_sigmas"]) == 6
    assert first["covariance"] != last["covariance"]

    assert length(result.trajectory_results) == 1
  end

  @tag :tmp_dir
  test "filter innovations, factors and smoothed history survive interchange", %{tmp_dir: dir} do
    source = JSON.decode!(File.read!(@manifest))

    for method <- ~w(filter filter_smoothed), filter <- ~w(extended unscented) do
      source =
        Map.merge(source, %{
          "method" => method,
          "history" => true,
          "estimator" => %{
            "filter" => filter,
            "covariance" => Orbital.Foundation.Matrix.diagonal([1, 1, 1, 1.0e-5, 1.0e-5, 1.0e-5])
          }
        })

      path = Path.join(dir, "solution.json")

      assert {:ok, _} =
               EstimationStudy.run(source, @fixtures,
                 output: path,
                 manifest_sha256: Encoding.content_digest(source)
               )

      {:ok, s} = Evidence.decode(File.read!(path))

      [r, h] =
        for key <- ~w(residuals history) do
          bytes = File.read!(Path.join(dir, s["references"][key] <> ".json"))
          assert {:ok, a} = Evidence.decode(bytes)
          assert Evidence.encode(a) == bytes
          a
        end

      assert Enum.all?([s, r, h], &(&1["filter"] == filter))
      assert {:error, _} = Evidence.validate(put_in(h, ["factor", "length"], 0))
      assert length(s["reporting_covariances"]) == 1
      assert length(hd(s["reporting_covariances"])["state"]) == 6
      assert h["smoothed"]["length"] == if(method == "filter", do: 0, else: h["count"] * 6)
      {:ok, w} = Columns.unpack(r["vectors"]["whitened"]["values"])
      assert_in_delta s["summary"]["nis"]["sum"], sum_squares(w), 1.0e-7
      assert s["summary"]["nis"]["dimensions"] == length(w)
      {:ok, all} = Columns.unpack(h["factor"])
      assert Enum.take(all, -21) == s["joint_covariance"]["lower"]
      [first | _] = all |> Enum.take(-21)
      assert_in_delta hd(hd(Product.covariance(s))), first * first, 1.0e-20
    end
  end

  test "malformed vector lengths, offsets, dictionaries, indices and trailing bytes fail validation" do
    s = JSON.decode!(File.read!(@reference))
    path = Path.join(Path.dirname(@reference), s["references"]["residuals"] <> ".json")
    a = JSON.decode!(File.read!(path))

    mutations = [
      put_in(a, ["columns", "dimension"], []),
      put_in(a, ["vectors", "initial", "offsets"], [0, 10]),
      update_in(a, ["columns", "status"], &[999 | tl(&1)]),
      update_in(a, ["columns", "index"], &[999 | tl(&1)]),
      update_in(a, ["vectors", "raw", "values", "data"], fn v ->
        Base.encode64(Base.decode64!(v) <> <<0>>)
      end)
    ]

    for bad <- mutations, do: assert({:error, _} = Evidence.decode(Evidence.encode(bad)))
  end

  @tag :tmp_dir
  test "input digest mismatch precedes parsing", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "fixes.json"), "broken")

    assert {:error, {:input_content_verification_failed, %{"reason" => "sha256_mismatch"}}} =
             EstimationStudy.run(JSON.decode!(File.read!(@manifest)), dir, [])
  end

  @tag :tmp_dir
  test "TDM segments retain track identities in the fit and report", %{tmp_dir: dir} do
    bytes = File.read!(Path.join(@fixtures, "range.kvn"))
    hash = Encoding.sha256_hex(bytes)
    source = JSON.decode!(File.read!(@manifest))

    input = tracking(%{"content" => bytes, "sha256" => hash}, 1000)

    source = Map.update!(source, "measurements", &(&1 ++ [input]))
    assert {:error, :earth_orientation_required} = EstimationStudy.run(source, @fixtures, [])
    source = Map.put(source, "earth_orientation", "nominal_zero")
    path = Path.join(dir, "result.json")

    assert {:ok, _} =
             EstimationStudy.run(source, @fixtures,
               output: path,
               manifest_sha256: Encoding.content_digest(source)
             )

    {:ok, s} = Evidence.decode(File.read!(path))

    assert s["configuration"]["frame_policy"]["kind"] == "nominal_zero"
    file = Path.join(dir, s["references"]["residuals"] <> ".json")
    assert {:ok, records} = Evidence.decode(File.read!(file))
    assert "invalid" in records["dictionaries"]["status"]

    assert Enum.any?(s["statistics"], fn g ->
             g["group"]["station_id"] == "SITE" and g["group"]["track_id"] == hash <> "/0"
           end)
  end

  @tag :tmp_dir
  test "verified tracking files release segments without mixing passes", %{tmp_dir: dir} do
    single = File.read!(Path.join(@fixtures, "range.kvn"))
    [_, segment] = :binary.split(single, "META_START")
    bytes = single <> "META_START" <> String.replace(segment, "640.0", "641.0")
    hash = Encoding.sha256_hex(bytes)

    input = tracking(%{"ref" => "passes", "sha256" => hash}, 1)
    path = Path.join(dir, "passes.kvn")
    refs = %{"passes" => path}
    File.write!(path, bytes)
    assert {:ok, [first, second], [_]} = EstimationStudy.Inputs.load([input], dir, refs)
    assert {first.track_id, first.observed} == {hash <> "/0", [640.0]}
    assert {second.track_id, second.observed} == {hash <> "/1", [641.0]}
    File.write!(path, bytes <> "INVALID")

    assert {:error, %{pointer: "/tdm/sha256"}} =
             EstimationStudy.Inputs.load([input], dir, refs)

    bad =
      put_in(input, ["tracking_input", "tdm", "sha256"], Encoding.sha256_hex(bytes <> "INVALID"))

    assert {:error, %{reason: %Orbital.Ccsds.ParseError{segment: 1}}} =
             EstimationStudy.Inputs.load([bad], dir, refs)
  end

  @tag :tmp_dir
  test "pinned Earth orientation identifies its bytes and keeps the CIP table out of the solution",
       %{tmp_dir: dir} do
    c04 = Path.expand("../../orbital_astro/test/fixtures/earth_orientation/c04.txt", __DIR__)
    digest = c04 |> File.read!() |> Encoding.sha256_hex()
    input = %{"path" => c04, "format" => "eop_c04", "sha256" => digest}
    source = JSON.decode!(File.read!(@manifest))
    epoch = Date.diff(~D[2016-12-30], ~D[2000-01-01]) * 86400
    offset = fn tag -> Map.update!(tag, "seconds", &(&1 + epoch)) end
    fixpath = Path.join(dir, "fixes.json")

    fixes =
      File.read!(Path.join(@fixtures, "fixes.json"))
      |> JSON.decode!()
      |> Map.update!("fixes", &Enum.map(&1, fn row -> Map.update!(row, "epoch", offset) end))

    bytes = JSON.encode!(fixes)
    File.write!(fixpath, bytes)

    source =
      source
      |> Map.put("earth_orientation", input)
      |> update_in(["state", "epoch"], offset)
      |> Map.update!("reporting_epochs", &Enum.map(&1, offset))

    source =
      Map.put(source, "measurements", [
        %{"path" => "fixes.json", "format" => "gnss", "sha256" => Encoding.sha256_hex(bytes)}
      ])

    out = Path.join(dir, "s.json")

    assert {:ok, _} =
             EstimationStudy.run(source, dir,
               output: out,
               manifest_sha256: Encoding.content_digest(source)
             )

    assert File.stat!(out).size < 65536
    assert {:ok, s} = Evidence.decode(File.read!(out))
    assert get_in(s, ~w(configuration frame_policy source sha256)) == digest
    assert Enum.any?(s["inputs"], &(&1["sha256"] == digest))

    assert {:error, {:input_content_verification_failed, _}} =
             EstimationStudy.run(
               put_in(source, ["earth_orientation", "sha256"], String.duplicate("0", 64)),
               dir,
               []
             )
  end

  defp assert_close(a, b) when is_number(a) and is_number(b),
    do: assert_in_delta(a, b, 1.0e-10 * max(abs(b), 1.0e-8))

  defp assert_close(a, b) when is_map(a) and is_map(b) do
    assert Map.keys(a) |> Enum.sort() == Enum.sort(Map.keys(b))
    Enum.each(a, fn {k, v} -> assert_close(v, b[k]) end)
  end

  defp assert_close(a, b) when is_list(a) and is_list(b) do
    assert length(a) == length(b)
    Enum.zip_with(a, b, &assert_close/2)
  end

  defp assert_close(a, b), do: assert(a == b)

  defp accepted(r, key) do
    v = r["vectors"][key]
    {:ok, xs} = Columns.unpack(v["values"])
    codes = List.to_tuple(r["dictionaries"]["status"])

    for {i, j, k} <- Enum.zip([v["offsets"], tl(v["offsets"]), r["columns"]["status"]]),
        elem(codes, k) == "accepted",
        do: Enum.slice(xs, i, j - i)
  end

  defp assert_opm_precision(actual, expected) do
    assert length(actual) == length(expected)
    for {a, e} <- Enum.zip(actual, expected), do: assert(abs(a - e) <= abs(e) * 1.0e-15)
  end

  defp sum_squares(xs), do: Enum.sum(Enum.map(xs, &(&1 * &1)))
  defp rms(xs), do: :math.sqrt(sum_squares(xs) / length(xs))

  defp tracking(src, sigma) do
    %{
      "noise" => %{"range" => sigma},
      "tracking_input" => %{
        "schema_contract" => "tracking_input.v1",
        "producer" => "example",
        "trust_boundary" => "external",
        "time_system" => "UTC",
        "tdm" => src,
        "spacecraft" => "SYNTHETIC",
        "stations" => [
          %{
            "participant" => "SITE",
            "station_id" => "SITE",
            "latitude_deg" => 0,
            "longitude_deg" => 0,
            "altitude_km" => 0,
            "minimum_elevation_deg" => 90
          }
        ]
      }
    }
  end

  test "offline two-way tracking reaches problem preparation with verified provenance" do
    alias Orbital.EstimationStudy.TrackingInput
    path = Path.expand("../../orbital_ccsds/test/fixtures/tdm/e19.kvn", __DIR__)
    hash = Encoding.sha256_hex(File.read!(path))

    input =
      tracking(%{"ref" => "pass", "sha256" => hash}, 1)["tracking_input"]
      |> Map.merge(%{"two_way_scaling" => "half", "spacecraft" => "CAS"})
      |> update_in(["stations"], fn [s] ->
        [%{s | "participant" => "DSS-14", "minimum_elevation_deg" => 0}]
      end)

    load = fn doc ->
      TrackingInput.load(doc, %{range: 1.0, azel: 0.01}, %{"pass" => path}, km_per_ru: 0.001)
    end

    assert {:ok, [first | _] = ms, %{"sha256" => ^hash, "originator" => origin}} = load.(input)
    assert is_binary(origin)

    file = %{
      "tracking_input" => input,
      "noise" => %{"range" => 1.0, "azel" => 0.01},
      "km_per_ru" => 0.001
    }

    assert {:ok, ^ms, [%{"km_per_ru" => 0.001}]} =
             EstimationStudy.Inputs.load([file], "", %{"pass" => path})

    assert {:error, :invalid_measurement_file} =
             EstimationStudy.Inputs.load([Map.put(file, "scaling", "half")], "", %{"pass" => path})

    state = StateVector.new!({7000, 0, 0}, {0, 7.5, 0}, first.epoch, Frame.gcrf())

    scenario =
      Scenario.new!("test", Spacecraft.new!("sat", 1), state, duration_s: 3600, output_step_s: 60)

    assert {:ok, _} =
             Orbital.Estimation.Problem.prepare(
               scenario,
               [{Orbital.Astro.Propagators.Numerical.Gravity, [degree: 0]}],
               ms,
               frame_policy: Orbital.Astro.EarthOrientation.Timeline.nominal()
             )

    assert {:error, %{pointer: "/two_way_scaling", segment: 0}} =
             load.(Map.delete(input, "two_way_scaling"))

    assert {:error, %{pointer: "/time_system", segment: 0}} =
             load.(%{input | "time_system" => "TAI"})

    assert {:error, %{pointer: "/stations", segment: 0}} =
             load.(put_in(input, ["stations", Access.at(0), "participant"], "other"))
  end
end
