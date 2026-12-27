defmodule Orbital.Radiation.DoseTest do
  use ExUnit.Case, async: true
  alias Orbital.Radiation.{Dose, Native, Mission, Orbit, TrappedFlux, Spectrum, Synthetic}

  # Constant stopping response, range 10 and unit detector factors.
  defp tables do
    ones = fn n -> List.duplicate(1, n) end
    axis = fn n -> Enum.to_list(1..n) end

    p = [
      axis.(133),
      List.duplicate(10, 133),
      axis.(28),
      ones.(28),
      axis.(49),
      Enum.to_list(0..50),
      ones.(49 * 13 * 51)
    ]

    e = [
      axis.(81),
      List.duplicate(10, 81),
      ones.(81),
      axis.(14),
      ones.(28),
      Enum.map(0..32, &(&1 / 20)),
      Enum.to_list(0..50),
      axis.(37),
      axis.(47),
      ones.(14 * 2226)
    ]

    encode = fn dims, rows ->
      "synthetic\n" <> dims <> "\n" <> Enum.join(List.flatten(rows), " ")
    end

    %{
      resource:
        Native.dose_tables(encode.("133 28 49 51 11", p), encode.("81 14 33 51 37 47 11", e)),
      pins: :synthetic
    }
  end

  defp prepare(t, opts \\ []) do
    Dose.prepare!(
      t,
      Keyword.merge(
        [
          depths: [0.1, 0.2, 0.4],
          depth_unit: :g_cm2,
          detector: :silicon,
          proton_grid: {1, 4, 101}
        ],
        opts
      )
    )
  end

  defp source(values \\ [1, 0.25, 0.0625]),
    do: %{species: :proton, label: :solar, energies_mev: [1, 2, 4], differential_fluence: values}

  test "analytic inverse-square fluence, short quadrature windows and full sphere" do
    t = tables()

    for n <- [3, 4, 6, 8, 10, 101] do
      m = prepare(t, proton_grid: {1, 4, n})
      d = Dose.fold(m, [source()]).dose_rad
      expected = 1.6021892e-8 * :math.log(4) / 40
      assert d.semi_infinite == d.finite_slab
      for v <- d.solid_sphere.total, do: assert_in_delta(v, 2 * expected, 1.0e-21)
      for v <- d.semi_infinite.proton, do: assert_in_delta(v, expected, 1.0e-21)
    end
  end

  test "pinned data, dimensions, support and extrema" do
    assert_raise ArgumentError, ~r/SHA-256/, fn -> Dose.tables!("", "") end
    t = tables()

    for opts <- [
          [depths: [1, 2]],
          [depths: [1, 1, 2]],
          [depths: [1, 2, 51]],
          [nuclear: :bad],
          [detector: :unknown],
          [electron_grid: {2, 1, 100}]
        ] do
      assert_raise ArgumentError, fn -> prepare(t, opts) end
    end

    m = prepare(t)

    for values <- [[0, 1, 0], [1, 0, 1], [-1, 2, 3], [1, 2]] do
      assert_raise ArgumentError, fn -> Dose.fold(m, [source(values)]) end
    end

    outside = %{source() | energies_mev: [0.5, 2, 4]}
    assert_raise ArgumentError, fn -> Dose.fold(m, [outside]) end
    assert hd(Dose.fold(m, [outside], truncate: true).sources).provenance["truncated"]
    r = Dose.fold(m, [source([0, 1, 1]), source([0, 0, 0])])
    assert [a, b] = r.sources
    assert a.provenance["trimmed"] == [1, 0]
    assert [[first, last]] = a.provenance["windows_mev"]
    assert_in_delta first, 2, 1.0e-12
    assert_in_delta last, 4, 1.0e-12
    assert b.dose_rad.solid_sphere.total == [0.0, 0.0, 0.0]
    assert r.dose_rad == a.dose_rad
  end

  test "map gaps split the spline and record excluded trapezoids" do
    m = prepare(tables())

    bins =
      for {e, v} <- Enum.zip([1, 1.5, 2, 3, 4], [1, 1, -1, 1, 1]),
          do: %{energy_mev: e, differential_fluence: v, differential_seconds: %{valid: 1}}

    f = %{bins: bins, provenance: %{"species" => "proton"}, duration_s: 1}
    [s] = Dose.fold(m, [%{label: :map, fluence: f}]).sources
    assert s.provenance["clipped_mev"] == [2.0]
    assert length(s.provenance["windows_mev"]) == 2
    assert_in_delta s.provenance["dropped_gap_fraction"], 1 / 3, 1.0e-12
  end

  test "paired streaming matches packed integration across a chunk and short final step" do
    m = Synthetic.prepare()
    src = Orbit.source(:leo)
    {a, b} = TrappedFlux.paired_fluence({m, [1, 2]}, {m, [3, 10]}, src, step_s: 21)

    for f <- [a, b] do
      full =
        TrappedFlux.sample(m, src, Enum.map(f.bins, & &1.energy_mev), step_s: 21)
        |> Spectrum.fluence()

      assert Map.delete(f, :bins) == Map.delete(full, :bins)

      for {x, y} <- Enum.zip(f.bins, full.bins) do
        assert x.differential_seconds == y.differential_seconds
        assert x.integral_seconds == y.integral_seconds

        assert_in_delta x.differential_fluence,
                        y.differential_fluence,
                        abs(y.differential_fluence) * 1.0e-12

        assert_in_delta x.integral_fluence, y.integral_fluence, abs(y.integral_fluence) * 1.0e-12
      end
    end
  end

  test "representative duration and external source contribute once" do
    map = Synthetic.prepare()
    model = fn k -> %{map | provenance: Map.put(map.provenance, "species", k)} end

    phase = %{
      label: :first,
      source: Orbit.source(:leo),
      electron: model.("electron"),
      proton: model.("proton"),
      electron_mev: [1, 2, 3],
      proton_mev: [1, 2, 3],
      step_s: 120
    }

    other = Map.merge(phase, %{label: :second, duration_s: 172_800})
    r = Mission.dose(prepare(tables()), [phase, other], external: [source()])
    [a, b] = r.phases
    [extra] = r.external

    for g <- Map.keys(r.dose_rad) do
      for {v, w, u, total} <-
            Enum.zip([
              a.dose_rad[g].total,
              b.dose_rad[g].total,
              extra.dose_rad[g].total,
              r.dose_rad[g].total
            ]) do
        assert v > 0
        assert_in_delta w, 2 * v, v * 1.0e-12
        assert_in_delta total, 3 * v + u, v * 1.0e-12
      end
    end
  end

  test "sphere fallbacks and grids beyond the reference dimension" do
    t = tables()
    e = %{source() | species: :electron}

    for {depths, expected} <- [{[1, 21, 30], :flat}, {[1, 2, 30], :two_point}] do
      s = hd(Dose.fold(prepare(t, depths: depths), [e]).sources)

      assert %{"component" => "electron", "status" => Atom.to_string(expected)} in s.provenance[
               "sphere_flags"
             ]

      assert List.last(s.dose_rad.solid_sphere.electron) == 0
    end

    depths = for i <- 1..1000, do: i / 100
    m = prepare(t, depths: depths, depth_unit: :mm_al)
    assert length(Dose.fold(m, [source()]).dose_rad.solid_sphere.total) == 1000
    assert List.last(m.depths_g_cm2) == 2.7
  end

  test "isolated map samples contribute no interpolated dose and remain visible" do
    m = prepare(tables())

    for {flux, isolated, lost} <- [
          {[1, 1, -1, 1, -1, 1, 1], [2.5], 0.5},
          {[0, 0, 0, 1, 0, 0, 0], [2.5], 1.0},
          {[1, 0, 1, 1, 1, 0, 1], [1.0, 4.0], 0.5}
        ] do
      bins =
        for {v, i} <- Enum.with_index(flux),
            do: %{
              energy_mev: 1 + i / 2,
              differential_fluence: v,
              differential_seconds: %{valid: 1}
            }

      f = %{bins: bins, provenance: %{"species" => "proton"}, duration_s: 1}
      [s] = Dose.fold(m, [%{label: :map, fluence: f}]).sources
      assert s.provenance["isolated_mev"] == isolated
      assert s.provenance["isolated_count"] == length(isolated)
      assert_in_delta s.provenance["dropped_gap_fraction"], lost, 1.0e-12
      if lost == 1.0, do: assert(s.dose_rad.semi_infinite.total == [0.0, 0.0, 0.0])
    end
  end

  test "response and curve identities distinguish grids and spectra" do
    t = tables()
    m = prepare(t)

    assert m.provenance["ref"] ==
             "shieldose2@sha256:" <>
               Orbital.Artifact.CanonicalTerm.digest!(Map.delete(m.provenance, "ref"))

    refute m.provenance["ref"] == prepare(t, depths: [1, 2, 3]).provenance["ref"]
    a = Dose.fold(m, [source()])
    assert a.provenance["ref"] == Dose.fold(m, [source()]).provenance["ref"]
    refute a.provenance["ref"] == Dose.fold(m, [source([1, 2, 3])]).provenance["ref"]
    assert a.provenance["response"] == m.provenance
  end
end
