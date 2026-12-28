defmodule Orbital.Conjunction.Pc3DTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction
  alias Orbital.Conjunction.{Pc3D, Cdm, Covariance, Pc3DNative}
  alias Orbital.Foundation.{StateVector, Frame, Epoch}
  @close_fit "000039574_conj_000045957_20210115_194737_20210112_152605"
  @dir Path.join(__DIR__, "fixtures/cara")
  defp read(name), do: JSON.decode!(File.read!(Path.join(@dir, name)))["cases"]

  defp objects(row, ref) do
    covariances = ref["covariances"] || Enum.map(row["objects"], & &1["covariance"])

    Enum.zip_with(row["objects"], covariances, fn obj, c ->
      [x, y, z, u, v, w] = obj["state"]
      {StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(0), Frame.gcrf()), {:inertial, c}}
    end)
  end

  test "all published counts, usage indicators and exact binomial agreement intervals" do
    refs = read("pc3d.json")
    messages = File.read!(Path.join(@dir, "messages.json.gz")) |> :zlib.gunzip() |> JSON.decode!()

    results =
      for row <- read("offset_variation.json"), id = row["id"], ref = refs[id] do
        r = row["radius_km"]

        d =
          if half = ref["half_s"] do
            [{p, a}, {s, b}] = objects(row, ref)
            window = {-half, half}
            actual = Pc3D.evaluate(p, a, s, b, r, window)
            fixed = Pc3D.evaluate(p, a, s, b, r, window, sphere: :lebedev_5810)
            compare_rules(actual, fixed, id)

            if id in ~w(Spreadsheet1 Spreadsheet2 Spreadsheet4 Spreadsheet8 Spreadsheet9 Spreadsheet10 Spreadsheet11) do
              {:ok, n} =
                Conjunction.assess(p, a, s, b, r,
                  offset_variation: [centre: :declared_tca],
                  pc3d: [mode: :triggered, window_s: window]
                )

              assert n.pc3d.nc === actual.nc
              assert :extended in n.pc3d.trigger or :offset in n.pc3d.trigger

              if id == "Spreadsheet2" do
                refute n.offset_variation.exceeds_boundary?
                assert n.pc3d.usage.basis == :curvilinear
                assert n.pc3d.trigger == [:extended, :offset]
                assert n.pc3d.nc > 2.5 * n.probability
                assert n.pc3d.peaks > 1 and n.pc3d.review?
              end
            end

            actual
          else
            {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages[id], profile: :producer)
            {:ok, n} = Cdm.assess(msg, radius_km: r, pc3d: true)
            {:ok, fixed} = Cdm.assess(msg, radius_km: r, pc3d: [sphere: :lebedev_5810])
            compare_rules(n.pc3d, fixed.pc3d, id)
            assert n.pc3d.status == :converged, id

            assert (n.pc3d.offset > 0.75 or n.pc3d.extended > 0.5 or n.pc3d.sharp_integrand?) ==
                     ref["violations"] > 0,
                   id

            n.pc3d
          end

        assert d.status == :converged, id
        if id == "Spreadsheet12", do: assert(d.peaks == 3 and d.review?)
        assert d.evaluations in 1..8192 and d.pop_iterations <= 100 * d.evaluations
        assert_in_delta d.nc, ref["nc"], ref["nc"] * 0.001, id
        [l, h] = ref["interval_6"]
        assert d.nc > l and d.nc < h, id
        [l, h] = ref["interval_3"]
        assert (d.nc <= l or d.nc >= h) == (id == "Spreadsheet12"), id
        {id, d.nc < ref["lo"] or d.nc > ref["hi"]}
      end

    assert length(results) == 65

    # Resolving the grazing layer moves the borderline workbook count
    # just inside its published 95% interval.
    assert for({id, true} <- results, do: String.split(id, "_") |> hd()) ==
             ~w(000040115 000043613 Spreadsheet12)
  end

  defp compare_rules(actual, fixed, id) do
    assert actual.evaluated? and fixed.evaluated?
    assert fixed.sphere.rule == :lebedev_5810
    assert fixed.sphere.adaptive_samples == 0
    assert fixed.sphere.accepted_by_rule == %{band: 0, meridian: 0, zero_speed: 0, cap: 0}
    assert fixed.sphere.fallbacks == %{density: 0, velocity: 0, estimate: 0}
    assert fixed.sphere.max_nodes == 5810
    assert fixed.sphere.mean_nodes == 5810.0
    assert fixed.sphere.max_error_estimate == nil
    assert actual.sphere.rule == :adaptive
    w = actual.sphere
    assert w.calls == w.adaptive_samples + Enum.sum(Map.values(w.fallbacks))
    assert w.adaptive_samples == Enum.sum(Map.values(w.accepted_by_rule))
    assert w.max_nodes <= 5810 + 5776
    assert w.mean_nodes <= w.max_nodes

    case id do
      "Spreadsheet7" -> assert w.accepted_by_rule.meridian > w.calls / 2
      "Spreadsheet12" -> assert w.accepted_by_rule.zero_speed > w.calls / 2
      "Spreadsheet5" -> assert w.accepted_by_rule.cap > 0
      "Spreadsheet10" -> assert w.accepted_by_rule.cap > 0
      _ -> :ok
    end

    if w.adaptive_samples > 0, do: assert(w.max_error_estimate <= w.tolerance)

    assert Map.take(actual, [:status, :reason, :review?, :sharp_integrand?]) ==
             Map.take(fixed, [:status, :reason, :review?, :sharp_integrand?]),
           id

    if w.adaptive_samples == 0 do
      assert Map.drop(actual, [:sphere]) === Map.drop(fixed, [:sphere]), id
    end

    assert_in_delta actual.nc, fixed.nc, 1.0e-15 + 5.0e-4 * abs(fixed.nc), id
  end

  test "supplementary geometries preserve fixed results or rejection reasons" do
    refs = read("pc3d.json")

    for row <- read("offset_variation.json"), id = row["id"], not is_map(refs[id]) do
      [{p, a}, {s, b}] = objects(row, nil)
      r = row["radius_km"]
      {:ok, nominal} = Conjunction.assess(p, a, s, b, r)

      window =
        case nominal.coppola_bounds_s do
          {l, h} -> {l + nominal.linear_tca_offset_s, h + nominal.linear_tca_offset_s}
          _ -> {-1.0, 1.0}
        end

      [fixed, adaptive] =
        for adaptive <- [false, true] do
          Pc3DNative.calculate(pack(p, a), pack(s, b), r, window, false, 8192, %{
            adaptive: adaptive,
            profile: false
          })
        end

      assert fixed.reason == adaptive.reason, id
      assert fixed.evaluations == adaptive.evaluations, id
      assert fixed.refinements == adaptive.refinements, id
      assert_in_delta adaptive.nc, fixed.nc, 1.0e-15 + 5.0e-4 * abs(fixed.nc), id
    end
  end

  test "cost caps, non-SPD input and missing velocity blocks retain the nominal assessment" do
    ref = read("pc3d.json")["Spreadsheet2"]
    row = Enum.find(read("offset_variation.json"), &(&1["id"] == "Spreadsheet2"))
    [{p, {:inertial, a}}, {s, b}] = objects(row, ref)

    run = fn cov, opt ->
      Conjunction.assess(p, {:inertial, cov}, s, b, row["radius_km"], pc3d: opt)
    end

    assert {:error, :invalid_diagnostic_options} = run.(a, sphere: :unknown)

    assert {:error, :invalid_diagnostic_options} =
             Pc3D.evaluate(p, {:inertial, a}, s, b, 0.01, {-1, 1}, sphere: :unknown)

    {:ok, original} = run.(a, false)
    {:ok, limited} = run.(a, max_evaluations: 1)
    assert limited.pc3d.reason == :evaluation_budget_exhausted
    assert %{limited | pc3d: nil} === original
    assert {:error, :invalid_diagnostic_options} = run.(a, max_evaluations: 8193)

    for cov <- [Enum.take(a, 3), put_in(a, [Access.at(5), Access.at(5)], -1)] do
      {:ok, n} = run.(cov, true)
      assert n.pc3d.status == :unavailable
      assert n.probability == original.probability
    end
  end

  test "independent usage values and published workbook violations" do
    refs = read("usage.json")
    counts = read("pc3d.json")
    messages = File.read!(Path.join(@dir, "messages.json.gz")) |> :zlib.gunzip() |> JSON.decode!()
    assert map_size(refs) == 84
    assert Enum.count(refs, fn {_, row} -> Map.has_key?(row, "violations") end) == 53

    for row <- read("offset_variation.json") do
      id = row["id"]
      ref = Map.fetch!(refs, id)
      r = row["radius_km"]

      [{p, a}, {s, b}] =
        if row["objects"] do
          objects(row, counts[id])
        else
          {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages[id], profile: :producer)
          {:ok, {p, a, s, b, _, _}} = Cdm.inputs(msg, radius_km: r, offset_variation: true)
          [{p, a}, {s, b}]
        end

      u = Pc3DNative.usage(pack(p, a), pack(s, b), r)
      assert u.reason == ref["reason"], id
      assert u.solves <= 23 and u.iterations <= 100 * u.solves

      if u.reason == "converged" do
        assert u.level == ref["level"], id

        for field <- [:extended, :offset, :inaccurate] do
          assert_in_delta u[field], ref[Atom.to_string(field)], 1.0e-5, id
        end

        assert_usage_factors(id, u, ref)

        if code = ref["violations"] do
          flags = [u.inaccurate > 0.02, u.offset > 0.01, u.extended > 0.02]
          assert Enum.any?(flags) == code > 0, id

          assert flags == [div(code, 100) == 1, rem(div(code, 10), 10) == 1, rem(code, 10) == 1],
                 id
        end
      end
    end
  end

  # CARA TimeParabolaFit.m:60-95 takes the three lowest Q values unless rank
  # is lost. Here two are 2.275 us apart and the third is 0.307 s away.
  # The covariance has condition number 2.36e7 (κ·eps ≈ 5.25e-9). A change
  # in Q is amplified by σ²/(2·2.275e-6·0.307) ≈ 5.2e4 in relative width.
  # Extended is proportional to σ here. Budget half the 0.1% count allowance
  # for width and independently check the remaining factors at full precision.
  defp assert_usage_factors(id, u, ref) do
    width = if id == @close_fit, do: u.extended / ref["extended"], else: 1.0
    assert_in_delta width, 1.0, 5.0e-4, id
    assert_in_delta u.log_factor - :math.log(width), ref["log_factor"], 1.0e-4, id
    assert_in_delta u.proxy / width, ref["proxy"], 1.0e-4 * ref["proxy"], id
  end

  test "a width correction cannot absorb an independent log factor error" do
    ref = read("usage.json")[@close_fit]
    ratio = 1.0003

    u = %{
      extended: ref["extended"] * ratio,
      proxy: ref["proxy"] * ratio,
      log_factor: ref["log_factor"] + :math.log(ratio)
    }

    assert_usage_factors(@close_fit, u, ref)

    assert_raise ExUnit.AssertionError, fn ->
      assert_usage_factors(@close_fit, %{u | log_factor: u.log_factor + 0.001}, ref)
    end
  end

  defp pack(x, c) do
    {:ok, matrix} = Covariance.full(c, x)

    Enum.map(
      Tuple.to_list(x.position_km) ++ Tuple.to_list(x.velocity_km_s) ++ List.flatten(matrix),
      &(&1 * 1.0)
    )
  end

  test "strict indicator cutoffs, inclusive proxy gate and independent failure escalation" do
    base =
      Map.merge(Pc3D.usage_parameters(), %{
        status: :converged,
        extended: 0.02,
        offset: 0.01,
        inaccurate: 0.02,
        below_proxy?: false
      })

    assert Pc3D.triggers(base, nil, nil) == []
    assert Pc3D.triggers(%{base | extended: 0.021}, nil, nil) == [:extended]
    assert Pc3D.triggers(%{base | offset: 0.011}, nil, nil) == [:offset]

    for {nominal, proxy, expected} <- [
          {0.0, 9.0e-11, []},
          {0.0, 1.0e-10, [:inaccurate]},
          {1.0e-10, 0.0, [:inaccurate]}
        ] do
      u = %{base | inaccurate: 0.03, below_proxy?: Pc3D.below_proxy?(0.03, proxy, nominal)}
      assert Pc3D.triggers(u, nil, nil) == expected
    end

    assert Pc3D.triggers(%{base | status: :unconverged}, %{status: :skipped}, nil) == [
             :usage_unconverged
           ]

    assert Pc3D.triggers(%{status: :unavailable}, nil, nil) == [:usage_unconverged]
    assert Pc3D.triggers(base, %{status: :unavailable}, nil) == [:variation_unavailable]

    assert Pc3D.triggers(base, %{exceeds_boundary?: true, half_width_s: 2}, 1) == [
             :variation_exceeded,
             :long_encounter
           ]
  end
end
