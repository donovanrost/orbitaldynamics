defmodule Orbital.Conjunction.ScreeningSensitivityTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction
  alias Orbital.Conjunction.Screening
  alias Screening.{Policy, ReportSpec, Assessment}
  alias Orbital.Foundation.{Frame, Epoch, StateVector}

  @moduletag :tmp_dir
  setup_all do
    [{_, template} | _] =
      File.read!("test/fixtures/cara/messages.json.gz")
      |> :zlib.gunzip()
      |> JSON.decode!()
      |> Enum.sort()

    fields =
      JSON.decode!(File.read!("test/fixtures/example_screening_policy.json"))
      |> Map.merge(%{
        "radius_sources" => ["cara_relative_hbr", "caller_combined"],
        "caller_combined_m" => 15,
        "radius_sensitivity" => %{"pc3d" => "when_evaluated"}
      })

    %{
      template: template,
      fields: fields,
      opts: [source: "test", analysis_epoch: Epoch.new!(0, :tai)]
    }
  end

  defp run(c, fields, template) do
    {:ok, p} = Policy.parse(fields)
    {:ok, r} = Screening.run([{"test", template}], p, c.opts)
    assert {:ok, _} = ReportSpec.validate(r.report)
    hd(hd(r.report["events"])["updates"])
  end

  defp state(r, v), do: StateVector.new!(r, v, Epoch.new!(0, :tai), Frame.gcrf())
  defp covariance(x, z), do: {:inertial, {{x, 0, 0}, {0, 1, 0}, {0, 0, z}}}

  test "coincident positions, isotropic variance and radius-specific floor", c do
    p = state({7000, 0, 0}, {0, 7, 0})
    s = state({7000, 0, 0}, {0, -7, 0})
    cov = covariance(0.5, 0.5)
    radii = [0.0001, 0.002, 0.02]

    assert {:ok, selected, others} =
             Conjunction.assess_many(p, cov, s, cov, hd(radii), [], tl(radii))

    tiers =
      for {{:ok, res}, r} <- Enum.zip([selected | others], radii) do
        assert_in_delta res.probability, 1 - :math.exp(-r * r / 2), 1.0e-13
        assert {:ok, ^res} = Conjunction.assess(p, cov, s, cov, r)

        Policy.selection(
          Map.put(c.fields, "miss_le_radius_escalates", false),
          nil,
          res.probability,
          0,
          r * 1000
        )["tier"]
      end

    assert tiers == ~w(low elevated high)
    thin = covariance(0.5, 5.0e-13)

    assert {:ok, {:ok, %{remediated?: false}}, [{:ok, %{remediated?: true} = alt}]} =
             Conjunction.assess_many(p, thin, s, thin, 0.001, [], [0.02])

    assert {:ok, ^alt} = Conjunction.assess(p, thin, s, thin, 0.02)

    assert {:ok, {:ok, _}, [{:error, :projected_covariance_requires_remediation}]} =
             Conjunction.assess_many(p, thin, s, thin, 0.001, [npd: :reject], [0.02])
  end

  test "closed-form probabilities cross both thresholds without changing the selected tier", c do
    fields =
      c.fields
      |> Map.put("radius_sensitivity", %{"pc3d" => "off"})
      |> Map.put("pc_thresholds", %{"elevated" => 0.46, "high" => 0.62})
      |> Map.put("miss_le_radius_escalates", false)

    {:ok, msg} = Orbital.Ccsds.Cdm.decode(c.template)
    {first, second} = msg.objects
    # Independent isotropic position errors of 50 m² per axis sum to σ = 10 m.
    object = fn o, vy ->
      %{
        o
        | state: {7000.0, 0.0, 0.0, 0.0, vy, 0.0},
          covariance: %{o.covariance | values: {50.0, 0.0, 50.0, 0.0, 0.0, 50.0}}
      }
    end

    msg = %{msg | objects: {object.(first, 7.0), object.(second, -7.0)}}
    u = Assessment.build("test", msg, 0, 0, 0, fields, nil)
    assert u["tier"] == "low"
    assert_in_delta u["recomputed"]["probability"], 1 - :math.exp(-0.5), 1.0e-12
    sensitivity = u["radius"]["sensitivity"]
    assert sensitivity["tier_crossings"] == ["exclusion_radius_pair", "caller_combined"]
    assert Enum.map(sensitivity["alternatives"], & &1["tier"]) == ~w(elevated high)

    for row <- sensitivity["alternatives"] do
      assert_in_delta row["pc"], 1 - :math.exp(-(row["m"] ** 2) / 200), 1.0e-12
      refute Map.has_key?(row, "pc3d")
    end
  end

  test "elongated encounter matches the independent radial integral at every alternative" do
    [_, row, _] = JSON.decode!(File.read!("test/fixtures/cara/omitron.json"))
    [_, truth] = JSON.decode!(File.read!("test/fixtures/golden.json"))["omitron"]

    [p, s] =
      for o <- [row["primary"], row["secondary"]],
          do: state(List.to_tuple(o["position"]), List.to_tuple(o["velocity"]))

    cp = {:inertial, row["primary"]["covariance"]}
    cs = {:inertial, row["secondary"]["covariance"]}
    [r | rs] = row["radii_km"]
    {:ok, selected, others} = Conjunction.assess_many(p, cp, s, cs, r, [], rs)

    for {{:ok, res}, radius, ref} <- Enum.zip([[selected | others], [r | rs], truth]) do
      assert {:ok, ^res} = Conjunction.assess(p, cp, s, cs, radius)
      assert_in_delta res.probability, ref, ref * 2.0e-8
    end
  end

  test "distinct values include ineligible sources, equal values share one calculation", c do
    fields = Map.put(c.fields, "caller_combined_m", 13)
    u = run(c, fields, c.template)

    assert [%{"sources" => ["caller_combined", "exclusion_radius_pair"]}] =
             u["radius"]["sensitivity"]["alternatives"]

    u = run(c, Map.put(fields, "caller_combined_m", 10), c.template)

    assert [%{"sources" => ["exclusion_radius_pair"]}] =
             u["radius"]["sensitivity"]["alternatives"]
  end

  test "zero alternative radius keeps 2-D evidence when 3-D is unavailable", c do
    fields = Map.put(c.fields, "caller_combined_m", 0)
    u = run(c, fields, c.template)

    assert [
             %{
               "m" => m,
               "pc" => pc,
               "pc3d" => %{"status" => "unavailable", "reason" => "zero_radius"}
             },
             _
           ] = u["radius"]["sensitivity"]["alternatives"]

    assert m == 0 and pc == 0
  end

  test "declared tier uses reported Pc and inclusive miss escalation independently of Nc", c do
    bytes = String.replace(c.template, ~r/^MISS_DISTANCE\s*=.*$/m, "MISS_DISTANCE = 15 [m]")
    fields = Map.put(c.fields, "pc_metric", "reported") |> Map.delete("diagnostics")
    u = run(c, fields, bytes)
    assert u["tier"] == "elevated"
    assert u["radius"]["sensitivity"]["tier_crossings"] == ["caller_combined"]
    assert "radius_tier_sensitive" in u["flags"]

    assert Assessment.review?(%{
             u
             | "flags" => ["radius_tier_sensitive"],
               "quality" => "checks_passed"
           })

    for row <- u["radius"]["sensitivity"]["alternatives"] do
      assert row["pc3d"]["reason"] == "selected_not_evaluated"
    end

    v = run(c, Map.put(fields, "miss_le_radius_escalates", false), bytes)
    assert v["radius"]["sensitivity"]["tier_crossings"] == []
  end

  test "no selection, failed setup and indeterminate comparisons retain every candidate", c do
    fields = c.fields |> Map.delete("caller_combined_m") |> Map.put("radius_sources", [])
    u = run(c, fields, c.template)
    assert u["recomputed"]["error"] == "missing_radius"
    assert u["tier"] == "indeterminate"
    assert u["radius"]["sensitivity"]["tier_crossings"] == []
    assert [%{"pc" => a}, %{"pc" => b}] = u["radius"]["sensitivity"]["alternatives"]
    assert b > a
    bytes = String.replace(c.template, ~r/^REF_FRAME\s*=.*$/m, "REF_FRAME = ITRF")
    v = run(c, c.fields, bytes)
    assert length(v["radius"]["sensitivity"]["alternatives"]) == 2

    for row <- v["radius"]["sensitivity"]["alternatives"] do
      assert row["error"] == "earth_orientation_required"
      refute row["tier_crossing"]
    end
  end

  test "Nc crosses separately, partition and decisions are verified, both switches bind replay",
       c do
    fields =
      Map.put(c.fields, "orbit_quality", %{
        "edition" => "cara_rev2",
        "checks" => %{"geopotential_order" => "warn"}
      })

    {:ok, p} = Policy.parse(fields)

    input =
      for i <- 1..8,
          do:
            {to_string(i),
             String.replace(c.template, ~r/^MESSAGE_ID\s*=.*$/m, "MESSAGE_ID = #{i}")}

    {:ok, r} = Screening.run(input, p, c.opts)
    assert {:ok, _} = ReportSpec.validate(r.report)
    u = hd(hd(r.report["events"])["updates"])
    member = Enum.find(r.report["members"], &(&1["name"] == u["member"]))
    summary = u["radius"]["sensitivity"]
    assert summary["pc3d_tier_crossings"] == ["caller_combined"]
    assert summary["tier_crossings"] == []
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(c.template)
    [a, b] = summary["alternatives"]

    for row <- [a, b] do
      {:ok, full} = Conjunction.Cdm.assess(msg, radius_km: row["m"] / 1000, pc3d: true)
      assert row["pc"] === full.probability
      assert row["pc3d"]["nc"] === full.pc3d.nc
    end

    for rows <- [
          [a],
          [a, b, b],
          [a, Map.put(b, "tier", "low")],
          [a, put_in(b, ["pc3d", "tier_crossing"], false)]
        ] do
      refute ReportSpec.valid_update?(
               put_in(u, ["radius", "sensitivity", "alternatives"], rows),
               fields,
               member
             )
    end

    path = Path.join(c.tmp_dir, "result")

    for key <- ~w(orbit_quality radius_sensitivity) do
      {:ok, changed} = Policy.parse(Map.delete(fields, key))

      assert {:error, :policy_mismatch} =
               Screening.replay_to(input, changed, c.opts, r.lock, path)
    end

    assert {:ok, _} =
             Screening.replay_to(
               Enum.reverse(input),
               p,
               c.opts ++ [workers: 3, sort_bytes: 4096],
               r.lock,
               path
             )

    assert :ok = Screening.verify(path)
    assert Screening.materialize(path) == r.report
  end
end
