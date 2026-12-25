defmodule Orbital.Conjunction.ScreeningTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.Screening
  alias Screening.{Policy, ReportSpec}
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.EarthOrientation.Parameters

  setup_all do
    dir = Path.join(__DIR__, "fixtures")
    fields = File.read!(Path.join(dir, "example_screening_policy.json")) |> JSON.decode!()

    files =
      File.read!(Path.join(dir, "cara/messages.json.gz"))
      |> :zlib.gunzip()
      |> JSON.decode!()
      |> Enum.sort()

    refs =
      File.read!(Path.join(dir, "cara/cdms.json")) |> JSON.decode!() |> Map.new(&{&1["id"], &1})

    %{fields: fields, files: files, refs: refs, template: elem(hd(files), 1)}
  end

  defp run(files, fields, opts \\ []) do
    {:ok, p} = Policy.parse(fields)

    {:ok, r} =
      Screening.run(
        files,
        p,
        Keyword.merge(
          [source: "test collection", analysis_epoch: Epoch.new!(900_000_000, :tai)],
          opts
        )
      )

    r
  end

  defp row(run), do: hd(hd(run.report["events"])["updates"])

  defp field(bytes, key, value),
    do: String.replace(bytes, Regex.compile!("^#{key}\\s*=.*$", "m"), "#{key} = #{value}")

  defp example(name),
    do:
      File.read!(Path.join([__DIR__, "../../orbital_ccsds/test/fixtures/cdm", name]))
      |> String.replace("−", "-")

  test "CARA workbook, profile evidence, JSON round trip and content binding", c do
    fields = Map.delete(c.fields, "diagnostics")
    r = run(c.files, fields, cdm_profile: :producer)
    assert length(r.report["events"]) == 53
    assert r.report["counts"]["quality"] == %{"insufficient_evidence" => 53}
    assert r.report["counts"]["review_required"] == 26

    for e <- r.report["events"] do
      [u] = e["updates"]
      ref = c.refs[u["message_id"]]
      assert u["radius"]["source"] == "cara_relative_hbr"
      assert_in_delta u["radius"]["m"] / 1000, ref["radius_km"], 1.0e-12
      assert abs(u["recomputed"]["probability"] / ref["probability"] - 1) < 1.0e-6
      assert [_, _] = u["recomputed"]["sigma_km"]
      assert e["tca_passed"]

      assert [%{"profile" => "cara", "field" => "combined", "line" => "HBR" <> _}] =
               u["comment_evidence"]
    end

    assert Enum.count(
             r.report["events"],
             &("radius_sources_disagree" in hd(&1["updates"])["flags"])
           ) == 52

    assert Enum.any?(r.report["events"], fn e ->
             "radius_sources_disagree" in hd(e["updates"])["flags"] and not e["review_required"]
           end)

    for event <- r.report["events"],
        hd(event["updates"])["flags"] == ["radius_sources_disagree"],
        event["latest_quality"] == "insufficient_evidence" do
      refute event["review_required"]
    end

    for mutate <- [
          fn [e | es] -> [Map.update!(e, "review_required", &(!&1)) | es] end,
          fn [e | es] ->
            [
              update_in(e, ["updates"], fn [u] -> [Map.put(u, "quality", "checks_passed")] end)
              | es
            ]
          end
        ] do
      altered = Map.update!(r.report, "events", mutate)

      altered =
        Map.put(
          altered,
          "report_sha256",
          Orbital.Artifact.Encoding.content_digest(Map.delete(altered, "report_sha256"))
        )

      assert ReportSpec.issues(altered, "$") != []
    end

    assert ReportSpec.digest(r.report) ==
             Orbital.Artifact.Encoding.content_digest(Map.delete(r.report, "report_sha256"))

    assert [] == ReportSpec.issues(JSON.decode!(JSON.encode!(r.report)), "$")
    assert ReportSpec.issues(put_in(r.report, ["counts", "events"], 0), "$") != []
    assert run(Enum.reverse(c.files), fields, cdm_profile: :producer) == r
  end

  test "producer evidence follows each member, check and replay selection", c do
    samples =
      File.read!(Path.join(__DIR__, "fixtures/cara/samples.json.gz"))
      |> :zlib.gunzip()
      |> JSON.decode!()

    b = samples["AlfanoTestCase01"]
    files = [{"a", b}, {"b", b}]
    assert [%{"status" => "rejected"}] = run([hd(files)], c.fields).report["members"]

    opts = [
      cdm_profile: :producer,
      source: "test collection",
      analysis_epoch: Epoch.new!(900_000_000, :tai)
    ]

    {:ok, p} = Policy.parse(c.fields)
    assert {:ok, r} = Screening.run(files, p, opts)
    assert {:ok, ^r} = Screening.replay(files, p, opts, r.lock)

    assert {:error, :screening_lock_mismatch} =
             Screening.replay(files, p, Keyword.delete(opts, :cdm_profile), r.lock)

    assert {:error, :invalid_screening_options} =
             Screening.run(files, p, Keyword.put(opts, :cdm_profile, :other))

    assert r.lock["selection"]["cdm_profile"] == "producer"

    assert [
             %{"deviations" => ds, "status" => "accepted"},
             %{"deviations" => ds, "status" => "duplicate"}
           ] = r.report["members"]

    assert length(ds) == 29
    assert "producer_deviation" in row(r)["flags"]
    assert row(r)["reported"]["RELATIVE_VELOCITY_R"] == -0.009963

    for {obj, offset} <- Enum.zip(row(r)["objects"], [0, 74]),
        {check, line} <- [
          {"accepted_residuals", 38},
          {"propagation_within_fit", 33},
          {"weighted_rms", 39}
        ] do
      assert obj["checks"][check]["status"] == "not_evaluated"

      assert obj["checks"][check]["inputs"]["source_deviation"] ==
               %{"supplied" => "NaN", "line" => line + offset, "interpretation" => "absent"}
    end

    assert {:ok, _} = ReportSpec.validate(r.report)
    assert [] == ReportSpec.issues(:json.decode(JSON.encode!(r.report)), "$")

    for changed <- [
          put_in(r.report, ["selection", "cdm_profile"], "strict"),
          put_in(
            r.report,
            ["members", Access.all(), "deviations", Access.at(0), "supplied_unit"],
            "km"
          ),
          put_in(r.report, ["events", Access.at(0), "updates", Access.at(0), "flags"], []),
          put_in(
            r.report,
            [
              "events",
              Access.at(0),
              "updates",
              Access.at(0),
              "objects",
              Access.at(0),
              "checks",
              "weighted_rms",
              "inputs",
              "source_deviation",
              "line"
            ],
            1
          )
        ] do
      refute ReportSpec.issues(Map.put(changed, "report_sha256", ReportSpec.digest(changed)), "$") ==
               []
    end

    conflict = run([{"a", b}, {"b", field(b, "OBS_USED", "1")}], c.fields, cdm_profile: :producer)

    assert Enum.map(conflict.report["members"], &{&1["status"], length(&1["deviations"])}) == [
             {"conflict", 29},
             {"conflict", 27}
           ]

    assert {:ok, _} = ReportSpec.validate(conflict.report)
    single = run([{"a", samples["SingleCovTestCase1-1"]}], c.fields, cdm_profile: :producer)
    inputs = hd(row(single)["objects"])["checks"]["accepted_residuals"]["inputs"]
    assert inputs["percent"] == 85.4
    assert inputs["source_deviation"]["interpretation"] == "table_unit"
    assert {:ok, _} = ReportSpec.validate(single.report)
  end

  test "signed drag evidence is informational for tier, review and quality", c do
    {id, b} = Enum.find(c.files, fn {id, _} -> String.starts_with?(id, "000030580") end)
    original = run([{id, b}], c.fields, cdm_profile: :producer)

    comparison =
      run([{id, Regex.replace(~r/^(CD_AREA_OVER_MASS|SEDR) += -.*\n/m, b, "")}], c.fields)

    assert [%{"deviations" => [%{"supplied" => "-0.048677"}, %{"supplied" => "-0.000001"}]}] =
             original.report["members"]

    assert "producer_deviation" in row(original)["flags"]
    assert original.report["counts"] == comparison.report["counts"]
    assert Map.delete(row(original), "flags") == Map.delete(row(comparison), "flags")
    assert {:ok, _} = ReportSpec.validate(original.report)
  end

  @tag :tmp_dir
  test "injected RTN blocks bind to representative member, wire object and physical epoch", c do
    [first, second] = String.split(c.template, ~r/(?=^OBJECT\s*=\s*OBJECT2)/m, parts: 2)
    marker = (10 * 6_378_137.0) ** 2

    replace = fn bytes ->
      Enum.reduce(~w(CR_R CT_T CN_N), bytes, fn key, b -> field(b, key, "#{marker} [m**2]") end)
    end

    bytes = first <> replace.(second)
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes)
    {:ok, tca} = Orbital.Ccsds.Cdm.tca(msg)

    model = %{
      matrix_km2: [[1, 0, 0], [0, 4, 0], [0, 0, 1]],
      query_epoch: tca,
      frame: :rtn_of_object_at_query_epoch,
      model_id: "test",
      model_digest: String.duplicate("a", 64)
    }

    {:ok, policy} = Policy.parse(c.fields)
    opts = [source: "test", analysis_epoch: tca]
    inputs = [{"a", bytes}, {"z", bytes}, {"bad", "invalid"}]
    inject = fn bindings -> Keyword.put(opts, :assumed_covariance, bindings) end
    binding = %{{"a", 1} => {:assumed, model}}
    assert {:ok, r} = Screening.run(inputs, policy, inject.(binding))
    path = Path.join(c.tmp_dir, "assumed")
    assert {:ok, _} = Screening.replay_to(inputs, policy, inject.(binding), r.lock, path)
    assert :ok = Screening.verify(path)
    u = row(r)
    assert is_number(u["recomputed"]["probability"])
    {primary, secondary} = msg.objects

    state = fn o ->
      {x, y, z, vx, vy, vz} = o.state
      {:ok, frame} = Orbital.Ccsds.Cdm.frame(o)
      Orbital.Foundation.StateVector.new!({x, y, z}, {vx, vy, vz}, tca, frame)
    end

    [a, b, c1, d, e, f] = for i <- 0..5, do: elem(primary.covariance.values, i) / 1.0e6
    supplied = {:rtn, [[a, b, d], [b, c1, e], [d, e, f]]}
    radius = u["radius"]["m"] / 1000
    p = state.(primary)
    s = state.(secondary)

    assert {:ok, nominal} =
             Orbital.Conjunction.assess(p, supplied, s, {:rtn, model.matrix_km2}, radius)

    assert nominal.probability === u["recomputed"]["probability"]
    :rand.seed(:exsss, {81, 32, 47})

    for _ <- 1..60 do
      v = for _ <- 1..3, do: (:rand.uniform() - 0.5) * 10 ** (:rand.uniform() * 6 - 3)
      extra = for x <- v, do: for(y <- v, do: x * y)
      {:ok, n} = Orbital.Conjunction.assess(p, supplied, s, {:rtn, extra}, radius)
      assert n.probability <= u["recomputed"]["known_covariance_bound"]["probability"]
    end

    assert u["recomputed"]["offset_variation"]["reason"] == "assumed_position_covariance"

    assert u["recomputed"]["known_covariance_bound"]["probability"] >=
             u["recomputed"]["probability"]

    assert is_number(u["recomputed"]["max_probability"]["probability"])
    assert "covariance_assumed" in u["flags"]
    assert [a, b] = u["objects"]
    assert a["covariance"]["source"] == "supplied" and b["covariance"]["source"] == "assumed"
    assert b["checks"]["nondefault_covariance"]["status"] == "failed"

    assert r.report["counts"]["assumed_updates"] == 1 and
             r.report["counts"]["assumed_events"] == 1

    assert [] == ReportSpec.issues(r.report, "$")

    for mutate <- [
          &Map.delete(&1, "known_covariance_bound"),
          &put_in(&1, ["known_covariance_bound", "probability"], -1.0)
        ] do
      altered =
        update_in(
          r.report,
          ["events", Access.at(0), "updates", Access.at(0), "recomputed"],
          mutate
        )

      altered = Map.put(altered, "report_sha256", ReportSpec.digest(altered))
      assert ReportSpec.issues(altered, "$") != []
    end

    assert {:ok, ^r} = Screening.replay(inputs, policy, inject.(binding), r.lock)
    assert {:error, :screening_lock_mismatch} = Screening.replay(inputs, policy, opts, r.lock)

    for key <- [{"z", 1}, {"missing", 1}, {"bad", 1}, {"a", 0}, {"a", 2}] do
      assert {:error, _} = Screening.run(inputs, policy, inject.(%{key => {:assumed, model}}))
    end

    for patch <- [
          %{query_epoch: Epoch.add(tca, 1)},
          %{frame: :inertial},
          %{model_digest: ""},
          %{model_id: ""},
          %{matrix_km2: [[0, 0, 0], [0, 1, 0], [0, 0, 1]]}
        ] do
      assert {:error, _} =
               Screening.run(
                 inputs,
                 policy,
                 inject.(%{{"a", 1} => {:assumed, Map.merge(model, patch)}})
               )
    end

    assert {:error, _} =
             Screening.run([{"a", bytes}, {"z", bytes <> "\n"}], policy, inject.(binding))

    both =
      run([{"a", replace.(first) <> replace.(second)}], c.fields,
        assumed_covariance: Map.put(binding, {"a", 0}, {:assumed, model})
      )

    assert row(both)["recomputed"]["known_covariance_bound"]["reason"] == "no_supplied_covariance"
    assert "assumed_covariance" in row(both)["flags"]
  end

  test "known-object density bound for either object across the workbook", c do
    statuses =
      for {id, bytes} <- c.files, i <- [0, 1] do
        {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes, profile: :producer)
        values = elem(msg.objects, i).covariance.values
        [a, b, d, e, f, g] = for j <- 0..5, do: elem(values, j) / 1.0e6
        opts = [radius_km: c.refs[id]["radius_km"]]
        block = {:rtn, [[a, b, e], [b, d, f], [e, f, g]]}
        assert {:ok, res} = Orbital.Conjunction.Cdm.assess(msg, opts, %{i => block})
        assert %Orbital.Conjunction{} = res

        case res.known_covariance_bound do
          %{status: :available, probability: upper} ->
            assert res.probability <= upper
            :available

          %{status: :unavailable, reason: reason} ->
            reason
        end
      end

    assert Enum.frequencies(statuses) == %{available: 106}
  end

  test "invalid diagnostic thresholds are rejected before evaluation", c do
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(c.template)

    for key <- [:max_decision_threshold, :variation_pc_floor], value <- ["x", -1, 1.1] do
      assert {:error, :invalid_diagnostic_options} =
               Orbital.Conjunction.Cdm.assess(msg, [{key, value}, {:radius_km, 0.01}])
    end
  end

  test "optional 3D review preserves nominal selection and validates flags and counts", c do
    assert {:error, :invalid_screening_policy} =
             Policy.parse(put_in(c.fields, ["diagnostics", "pc3d"], "sometimes"))

    off = update_in(c.fields, ["diagnostics"], &Map.delete(&1, "pc3d"))
    baseline = run(c.files, off, cdm_profile: :producer)
    refute Map.has_key?(baseline.report["counts"]["diagnostics"], "pc3d")

    full =
      run(c.files, put_in(c.fields, ["diagnostics", "pc3d"], "always"), cdm_profile: :producer)

    assert {:ok, _} = ReportSpec.validate(full.report)

    assert full.report["counts"]["diagnostics"]["pc3d"] == %{
             "usage_failures" => 0,
             "evaluated" => 53,
             "triggered" => 0,
             "skipped" => 0
           }

    assert full.report["counts"]["tiers"] == baseline.report["counts"]["tiers"]

    for {event, old} <- Enum.zip(full.report["events"], baseline.report["events"]) do
      [u] = event["updates"]
      [b] = old["updates"]
      assert Map.drop(u, ["flags", "recomputed"]) == Map.drop(b, ["flags", "recomputed"])
      assert Map.delete(u["recomputed"], "pc3d") == b["recomputed"]

      if u["recomputed"]["probability"] < 1.0e-160 do
        assert u["recomputed"]["pc3d"]["nc"] > 1.0e-6
        assert u["recomputed"]["pc3d"]["variation_skipped?"]
        assert "pc3d_tier_differs" in u["flags"] and event["review_required"]
      end
    end

    for {nominal, nc} <- [{"high", 1.0e-8}, {"low", 0.001}] do
      assert ["pc3d_tier_differs"] ==
               Screening.Assessment.pc3d_flags(
                 %{"status" => "converged", "nc" => nc, "review?" => false},
                 %{"tier" => nominal},
                 c.fields
               )
    end

    bad =
      put_in(
        full.report,
        ["events", Access.at(0), "updates", Access.at(0), "recomputed", "pc3d", "nc"],
        -1
      )

    assert ReportSpec.issues(bad, "$") != []
  end

  test "a resolved distant encounter gives zero without a spurious 3D review", c do
    {id, bytes} = Enum.find(c.files, fn {id, _} -> String.starts_with?(id, "000025994") end)
    [a, b] = String.split(bytes, ~r/(?=^OBJECT\s*=\s*OBJECT2)/m, parts: 2)

    shifted =
      Regex.replace(~r/^(X\s*=\s*)([-+0-9.Ee]+)/m, b, fn _, key, value ->
        {x, ""} = Float.parse(value)
        key <> Float.to_string(x + 1000.0)
      end)

    r = run([{id, a <> shifted}], c.fields, cdm_profile: :producer)
    assert {:ok, _} = ReportSpec.validate(r.report)
    u = row(r)

    assert %{
             "nc" => +0.0,
             "status" => "converged",
             "trigger" => ["offset"],
             "peaks" => 0,
             "edge?" => false,
             "review?" => false,
             "reason" => "below_numerical_range"
           } = u["recomputed"]["pc3d"]

    refute "pc3d_review" in u["flags"]
  end

  test "curvilinear duration catches all three slow updates below the variation floor", c do
    files = Enum.filter(c.files, fn {id, _} -> String.contains?(id, "48901_conj_000048903") end)
    assert length(files) == 3
    gated = run(files, c.fields, cdm_profile: :producer)
    assert {:ok, _} = ReportSpec.validate(gated.report)

    assert %{"triggered" => 3, "evaluated" => 3, "usage_failures" => 0} =
             gated.report["counts"]["diagnostics"]["pc3d"]

    for event <- gated.report["events"] do
      d = hd(event["updates"])["recomputed"]["pc3d"]
      assert d["variation_skipped?"]
      assert d["usage"]["basis"] == "curvilinear" and d["usage"]["below_proxy?"]
      assert d["trigger"] == ["extended", "offset"]
      assert d["nc"] > 1.0e-6 and event["review_required"]
    end

    for {key, value} <- [
          {"log_factor", 0.0},
          {"below_proxy?", false},
          {"offset", 0.0},
          {"proxy_cutoff", 0.1}
        ] do
      bad =
        put_in(
          gated.report,
          ["events", Access.at(0), "updates", Access.at(0), "recomputed", "pc3d", "usage", key],
          value
        )

      assert ReportSpec.issues(Map.put(bad, "report_sha256", ReportSpec.digest(bad)), "$") != []
    end

    open =
      run(files, put_in(c.fields, ["diagnostics", "variation_pc_floor"], 0),
        cdm_profile: :producer
      )

    for event <- open.report["events"] do
      d = hd(event["updates"])["recomputed"]["pc3d"]
      assert d["trigger"] == ["variation_exceeded", "extended", "offset"]
    end
  end

  test "decision thresholds use nominal Pc and report every skipped diagnostic", c do
    base = run(c.files, Map.delete(c.fields, "diagnostics"), cdm_profile: :producer)
    gated = run(c.files, c.fields, cdm_profile: :producer)

    group = fn r ->
      Map.new(r.report["events"], fn e ->
        [u] = e["updates"]
        {u["member"], u}
      end)
    end

    always = group.(base)

    for {name, u} <- group.(gated), key <- ~w(max_probability offset_variation) do
      exact = always[name]["recomputed"][key]

      case u["recomputed"][key] do
        %{"reason" => "cannot_reach_elevated", "upper_bound" => upper} ->
          assert upper >= exact["probability"]

        %{"reason" => "below_pc_floor", "floor" => floor} ->
          assert u["recomputed"]["probability"] < floor

        evaluated ->
          assert evaluated === exact
      end
    end

    assert gated.report["counts"]["diagnostics"]["offset_variation"]["skipped"] > 0

    for {e, i} <- Enum.with_index(gated.report["events"]),
        hd(e["updates"])["recomputed"]["max_probability"]["status"] == "skipped" do
      altered =
        update_in(
          gated.report,
          [
            "events",
            Access.at(i),
            "updates",
            Access.at(0),
            "recomputed",
            "max_probability",
            "upper_bound"
          ],
          &(&1 / 2)
        )

      if altered != gated.report do
        altered = Map.put(altered, "report_sha256", ReportSpec.digest(altered))
        assert ReportSpec.issues(altered, "$") != []
      end
    end

    assert [] == ReportSpec.issues(gated.report, "$")
  end

  test "member errors, deterministic duplicates, conflicts and verified replay", c do
    input = [{"z", c.template}, {"a", c.template}, {"bad", "bad"}]
    opts = [source: "test collection", analysis_epoch: Epoch.new!(900_000_000, :tai)]
    {:ok, p} = Policy.parse(c.fields)
    r = run(input, c.fields)

    assert [
             %{"status" => "accepted"},
             %{"status" => "rejected", "error" => %{"line" => 1}},
             %{"status" => "duplicate", "duplicate_of" => "a"}
           ] = r.report["members"]

    assert {:ok, ^r} = Screening.replay(Enum.reverse(input), p, opts, r.lock)
    assert {:error, :member_bytes_mismatch} = Screening.replay(tl(input), p, opts, r.lock)
    {:ok, p2} = Policy.parse(Map.put(c.fields, "tca_tolerance_s", 0))
    assert {:error, :policy_mismatch} = Screening.replay(input, p2, opts, r.lock)

    {:ok, eop} =
      Parameters.new(%{
        ut1_utc_s: 0.1,
        xp_arcsec: 0,
        yp_arcsec: 0,
        dx_mas: 0,
        dy_mas: 0,
        lod_s: 0
      })

    assert {:error, :earth_orientation_mismatch} =
             Screening.replay(input, p, [earth_orientation: eop] ++ opts, r.lock)

    assert {:error, {:member_errors, %{counts: %{"rejected" => 1}, sample: [%{"name" => "bad"}]}}} =
             Screening.run(input, p, [on_member_error: :fail] ++ opts)

    assert {:error, :invalid_collection} = Screening.run([{"a", "a"}, {"a", "b"}], p, opts)
    conflicts = run([{"other", c.template <> "\n"} | input], c.fields).report
    assert conflicts["counts"]["members"] == %{"conflict" => 3, "rejected" => 1}
    assert conflicts["events"] == []
  end

  test "min-anchored clustering, wire roles, creation ordering, peaks and mixed identity", c do
    base = example("b1c2-1.kvn")

    seq =
      for {id, minute} <- [{"z", "00"}, {"a", "02"}, {"b", "03"}, {"later", "50"}] do
        bytes = base |> field("TCA", "2010-03-13T22:#{minute}:00") |> field("MESSAGE_ID", id)

        bytes =
          if id == "a",
            do:
              bytes
              |> String.replace("12345", "SWAP")
              |> String.replace("30337", "12345")
              |> String.replace("SWAP", "30337"),
            else: bytes

        {id, bytes}
      end

    events = run(seq, c.fields).report["events"]
    assert Enum.sort(Enum.map(events, & &1["update_count"])) == [1, 1, 2]
    assert Enum.count(events, &("ambiguous_grouping" in &1["flags"])) == 2
    first = Enum.find(events, &(&1["update_count"] == 2))
    assert first["first_member"] == "a" and first["latest_member"] == "z"
    assert first["tier"] == "indeterminate" and first["review_required"]

    explicit =
      base
      |> field("CCSDS_CDM_VERS", "2.0")
      |> field("MESSAGE_ID", "v2")
      |> String.replace("\nTCA ", "\nCONJUNCTION_ID = event\nTCA ")

    extra = explicit |> field("MESSAGE_ID", "v2-other") |> String.replace("12345", "other")
    mixed = run([{"base", base}, {"v2", explicit}, {"other", extra}], c.fields).report
    assert %{"accepted" => 3} == mixed["counts"]["members"]
    assert length(mixed["events"]) == 2
    assert Enum.all?(mixed["events"], &("mixed_identity_overlap" in &1["flags"]))
    assert Enum.any?(mixed["events"], &("conjunction_id_pair_conflict" in &1["flags"]))
  end

  test "XML, unavailable metrics, inclusive thresholds and incomplete max", c do
    xml = example("b1c2-4.xml")
    u = row(run([{"xml", xml}], c.fields))
    assert u["recomputed"]["error"] == "missing_radius"
    assert u["tier"] == "indeterminate"

    fields =
      Map.merge(c.fields, %{"pc_metric" => "reported", "miss_le_radius_escalates" => false})

    for {pc, tier} <- [{0.0001, "high"}, {0.0000001, "elevated"}, {0, "low"}] do
      assert row(run([{"msg", field(c.template, "COLLISION_PROBABILITY", pc)}], fields))["tier"] ==
               tier
    end

    policy = Map.put(fields, "pc_metric", "max_of_both")

    assert %{"tier" => "indeterminate", "tier_floor" => "low", "selected_pc_lower_bound" => 0} =
             Policy.selection(policy, nil, 0, 10, nil)

    assert %{
             "tier" => "indeterminate",
             "tier_floor" => "elevated",
             "selected_pc_lower_bound" => 0.000001
           } = Policy.selection(policy, 0.000001, nil, 10, nil)

    assert %{"tier" => "indeterminate", "tier_floor" => nil, "selected_pc_lower_bound" => nil} =
             Policy.selection(policy, nil, nil, 10, nil)

    assert %{"tier" => "indeterminate", "tier_floor" => "low", "selected_pc" => 0} =
             Policy.selection(Map.put(fields, "miss_le_radius_escalates", true), 0, nil, 10, nil)

    assert %{"tier" => "high", "selected_pc_lower_bound" => 0.1} =
             Policy.selection(policy, 0.1, nil, 10, nil)

    assert %{"tier" => "indeterminate", "tier_floor" => nil} =
             Policy.selection(fields, {0.1, 0.2}, 0.3, 10, nil)

    assert {:error, _} = Policy.parse(Map.put(c.fields, "pc_metric", "percentile"))
  end

  test "profiles, OD inputs, NPD and invalid radii remain visible", c do
    bytes = c.template
    u = row(run([{"a", bytes}], Map.put(c.fields, "profiles", %{})))
    assert u["recomputed"]["error"] == "missing_radius"
    assert u["comment_evidence"] == []
    assert hd(u["objects"])["checks"]["propagation_within_fit"]["status"] == "not_evaluated"
    bad = String.replace(bytes, ~r/^COMMENT HBR =.*$/m, "COMMENT HBR = invalid [km]")
    assert "malformed_comment" in row(run([{"a", bad}], c.fields))["flags"]

    zero =
      Enum.reduce(~w(CR_R CT_R CT_T CN_R CN_T CN_N), bytes, fn key, b ->
        field(b, key, "0 [m**2]")
      end)

    u = row(run([{"a", zero}], c.fields))
    assert u["recomputed"]["error"] == "covariance_not_credible"
    assert hd(u["objects"])["checks"]["positive_definite"]["status"] == "failed"
    assert u["quality"] == "review_required"

    mean_radius_marker = (10 * 6_371_000.0) ** 2

    default =
      Enum.reduce(~w(CR_R CT_T CN_N), bytes, fn key, b ->
        field(b, key, "#{mean_radius_marker} [m**2]")
      end)

    assert row(run([{"a", default}], c.fields))["recomputed"]["error"] ==
             "covariance_not_credible"

    fixed = field(bytes, "REF_FRAME", "ITRF")

    assert row(run([{"a", fixed}], c.fields))["recomputed"]["error"] ==
             "earth_orientation_required"
  end

  test "SDS evidence keeps complete pairs, scale and DCP comments", c do
    bytes =
      c.template
      |> field("ORIGINATOR", "JSPOC")
      |> String.replace("EXCLUSION_VOLUME_RADIUS", "Exclusion Volume Radius")
      |> String.replace(
        ~r/COMMENT COVARIANCE_SCALE_FACTOR = [^\n]+/,
        "COMMENT Covariance Scale Factor = 1.25\nCOMMENT Operator Hard Body Radius = 0.00 [m]"
      )

    u = row(run([{"sds", bytes}], c.fields))
    assert u["radius"]["source"] == "exclusion_radius_pair"
    refute Map.has_key?(u["radius"]["candidates_m"], "operator_hbr_pair")
    assert "covariance_scale_factor_not_unity" in u["flags"]

    for o <- u["objects"] do
      assert Enum.any?(
               o["comment_evidence"],
               &(&1["field"] == "velocity" and length(&1["value"]) == 3)
             )
    end

    duplicate =
      String.replace(
        bytes,
        "COMMENT Exclusion Volume Radius",
        "COMMENT Exclusion Volume Radius = 2 [m]\nCOMMENT Exclusion Volume Radius",
        global: false
      )

    row = row(run([{"sds", duplicate}], c.fields))
    assert "conflicting_comment" in row["flags"]
    assert row["radius"]["m"] == nil
  end

  test "ITRF timeline replay binds interpolation, prediction policy and leap data", c do
    alias Orbital.Astro.EarthOrientation.{Series, Timeline}

    bytes =
      File.read!(
        Path.join(__DIR__, "../../orbital_astro/test/fixtures/earth_orientation/c04.txt")
      )

    {:ok, series} = Series.parse(bytes, format: :eop_c04)
    {:ok, tca} = Orbital.Ccsds.Epoch.to_epoch("2017-01-01T00:00:00", "UTC")
    {:ok, timeline} = Timeline.prepare(series, tca, tca)

    fixed =
      c.template
      |> field("REF_FRAME", "ITRF")
      |> field("TCA", "2017-01-01T00:00:00")
      |> field("CREATION_DATE", "2016-12-31T23:59:59")

    files = [{"leap", fixed}]
    r = run(files, c.fields, earth_orientation: timeline)
    assert row(r)["time_to_tca_s"] == 2
    {:ok, leap} = Screening.Assessment.tai("2016-12-31T23:59:60")
    assert row(r)["tca_tai_s"] - leap == 1
    assert is_number(row(r)["recomputed"]["probability"])
    binding = r.lock["selection"]["earth_orientation"]
    assert binding["dataset_ref"] == Orbital.Artifact.Dataset.ref(series.dataset)
    assert binding["source"]["column_set"] == "c04"
    assert binding["source"]["predicted"] == "allow"
  end

  test "native percentiles retain wire order, OD checks retain their inputs", c do
    # Reuse the reader's published example repairs.
    Code.require_file(Path.join(__DIR__, "../../orbital_ccsds/dev/cdm_examples.exs"))

    bytes =
      apply(CdmExamples, :repaired, ["p11-3.kvn"])
      |> field("ORIGINATOR", "JSPOC")
      |> String.replace(~r/^TIME_LASTOB_END.*$/m, fn line ->
        line <> "\nACTUAL_OD_SPAN = 1 [d]\nRESIDUALS_ACCEPTED = 75 [%]\nWEIGHTED_RMS = 2.5"
      end)

    fields =
      Map.merge(c.fields, %{"pc_metric" => "reported", "miss_le_radius_escalates" => false})

    u = row(run([{"percentiles", bytes}], fields))
    assert u["reported"]["COLLISION_PERCENTILE"] == [20, 50, 80]
    assert length(u["reported"]["COLLISION_PROBABILITY"]) == 3
    assert u["tier"] == "indeterminate"
    checks = hd(u["objects"])["checks"]
    assert is_number(checks["propagation_within_fit"]["inputs"]["fit_days"])
    assert checks["propagation_within_fit"]["status"] == "failed"
    assert checks["accepted_residuals"]["status"] == "failed"
    assert checks["weighted_rms"]["status"] == "failed"

    assert length(
             List.last(u["objects"])["covariance_metadata"]["DCP_SENSITIVITY_VECTOR_POSITION"]
           ) == 3
  end
end
