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
    r = run(c.files, c.fields)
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
    assert run(Enum.reverse(c.files), c.fields) == r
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

    assert {:error, {:member_errors, [_, _, _]}} =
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
