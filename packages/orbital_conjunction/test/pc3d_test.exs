defmodule Orbital.Conjunction.Pc3DTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction
  alias Orbital.Conjunction.{Pc3D, Cdm}
  alias Orbital.Foundation.{StateVector, Frame, Epoch}
  @dir Path.join(__DIR__, "fixtures/cara")
  defp read(name), do: JSON.decode!(File.read!(Path.join(@dir, name)))["cases"]

  defp objects(row, ref) do
    Enum.zip_with(row["objects"], ref["covariances"], fn obj, c ->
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
                assert n.pc3d.nc > 2.5 * n.probability
                assert n.pc3d.peaks > 1 and n.pc3d.review?
              end
            end

            actual
          else
            {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages[id], profile: :producer)
            {:ok, n} = Cdm.assess(msg, radius_km: r, pc3d: true)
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

    assert for({id, true} <- results, do: String.split(id, "_") |> hd()) ==
             ~w(000025994 000040115 000043613 Spreadsheet12)
  end

  test "cost caps, non-SPD input and missing velocity blocks retain the nominal assessment" do
    ref = read("pc3d.json")["Spreadsheet2"]
    row = Enum.find(read("offset_variation.json"), &(&1["id"] == "Spreadsheet2"))
    [{p, {:inertial, a}}, {s, b}] = objects(row, ref)

    run = fn cov, opt ->
      Conjunction.assess(p, {:inertial, cov}, s, b, row["radius_km"], pc3d: opt)
    end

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
end
