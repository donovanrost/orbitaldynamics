defmodule Orbital.EstimationStudyTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.Estimation.{Evidence, Filter.Algebra}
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

    assert length(result.trajectory_results) == 1
  end

  @tag :tmp_dir
  test "filter innovations, factors and smoothed history survive interchange", %{tmp_dir: dir} do
    source = JSON.decode!(File.read!(@manifest))

    for method <- ~w(filter filter_smoothed) do
      source =
        Map.merge(source, %{
          "method" => method,
          "history" => true,
          "estimator" => %{"covariance" => Algebra.diagonal([1, 1, 1, 1.0e-5, 1.0e-5, 1.0e-5])}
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

      assert length(s["reporting_covariances"]) == 1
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

    input = %{
      "format" => "tdm",
      "path" => "range.kvn",
      "sha256" => hash,
      "spacecraft" => "SYNTHETIC",
      "noise" => %{"range" => 1000},
      "stations" => %{"SITE" => %{"latitude_deg" => 0, "longitude_deg" => 0}}
    }

    source = Map.update!(source, "measurements", &(&1 ++ [input]))
    path = Path.join(dir, "result.json")

    assert {:ok, _} =
             EstimationStudy.run(source, @fixtures,
               output: path,
               manifest_sha256: Encoding.content_digest(source)
             )

    {:ok, s} = Evidence.decode(File.read!(path))

    assert Enum.any?(s["statistics"], fn g ->
             g["group"]["station_id"] == "SITE" and g["group"]["track_id"] == hash <> "/0"
           end)
  end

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
end
