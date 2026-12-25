defmodule Orbital.Astro.FK5Test do
  use ExUnit.Case, async: true
  alias Orbital.Astro.FrameTransform, as: F
  alias Orbital.Astro.EarthOrientation.{FK5, Model, Parameters, Series, Timeline, Matrix}
  alias Orbital.Foundation.{Frame, Epoch, StateVector, Vector3, CentralBody}
  @g Frame.gcrf()
  @m Frame.mod_fk5()
  @t Frame.tod_fk5()
  @p Frame.gtod_fk5()
  @i Frame.itrf()
  @r {-1033.479383, 7901.2952754, 6380.3565958}
  @v {-3.225636520, -2.872451450, 5.531924446}
  @inputs %{
    xp_arcsec: -0.140682,
    yp_arcsec: 0.333309,
    ut1_utc_s: -0.4399619,
    lod_s: 0.0015563,
    dx_mas: -0.205,
    dy_mas: -0.136,
    dpsi_mas: -52.195,
    deps_mas: -3.875
  }
  defp truth, do: File.read!("test/fixtures/fk5/reference.json") |> :json.decode()
  defp distance(a, b), do: Vector3.norm(Vector3.subtract(a, b))
  defp check(a, b, tol), do: assert(distance(a, List.to_tuple(b)) < tol)

  test "split-date ERFA angles and matrices, including unswitched eqeq94" do
    for row <- truth()["angles"] do
      s = row["day"] * 86400
      e = Epoch.new!(s, :tt)
      {{psi, _}, {eps, _}} = FK5.nut80(s)
      {ee, _} = FK5.eqeq94(s)
      gmst = Model.gmst82(s)
      assert_in_delta psi, hd(row["n"]), 1.0e-14
      assert_in_delta eps, List.last(row["n"]), 1.0e-14
      assert_in_delta elem(FK5.obl80(s), 0), row["eps"], 1.0e-14
      assert_in_delta ee, row["ee"], 1.0e-14
      # Emulated fused Horner matches ERFA. BEAM rounds multiply and add separately.
      assert_in_delta gmst, row["gmst"], 1.2e-13
      assert_in_delta gmst + ee, row["gst"], 1.2e-13

      for {frame, key} <- [{@m, "p"}, {@t, "pn"}] do
        {:ok, r} = F.prepare(@g, frame, e, :model_only)

        for {actual, expected} <- Enum.zip(Tuple.to_list(r.matrix), row[key]),
            do: check(actual, expected, 2.0e-15)
      end
    end
  end

  test "Ex 3-15 and two additional dates, direct reduction with and without observed poles" do
    {:ok, p} = Parameters.new(@inputs)

    for row <- truth()["states"] do
      epoch = Epoch.new!(row["utc"], :utc)
      state = StateVector.new!(@r, @v, epoch, @i)
      choice = if row["corrected"], do: :published_iau1980, else: :none
      policy = {:fk5, p, choice}

      for {dst, index} <- Enum.with_index([@p, @t, @m, @g]) do
        assert {:ok, %{state: moved, evidence: evidence}} =
                 F.transform(state, dst, CentralBody.earth(), policy)

        check(moved.position_km, Enum.at(row["position"], index), 2.0e-8)
        check(moved.velocity_km_s, Enum.at(row["velocity"], index), 2.0e-11)
        [r, v] = Enum.at(row["vallado"], index)
        # Single-JD UT1, frozen precession/nutation and LOD-only spin.
        check(moved.position_km, r, 2.0e-5)
        check(moved.velocity_km_s, v, 8.0e-8)

        if dst != @p do
          assert evidence.fk5_pole.choice == choice
          assert evidence.equation_of_equinoxes.pole_correction == row["corrected"]
        end

        {:ok, back} = F.prepare(dst, @i, epoch, policy)
        assert distance(F.position(back, moved.position_km), @r) < 1.0e-10
      end
    end
  end

  test "CIO closure is visible and model-specific" do
    e = Epoch.new!(134_509_888.386009, :utc)
    {:ok, p} = Parameters.new(@inputs)
    state = StateVector.new!(@r, @v, e, @i)

    for {choice, mm} <- [published_iau1980: 8.32, none: 914.35] do
      {:ok, legacy} = F.prepare(@i, @g, e, {:fk5, p, choice})
      {:ok, cio} = F.prepare(@i, @g, e, p)
      assert_in_delta distance(F.position(legacy, @r), F.position(cio, @r)) * 1.0e6, mm, 0.05
    end

    {:ok, result} = F.transform(state, @t, CentralBody.earth(), p)
    assert :fk5_cio_closure in result.evidence.known_limits
    {:ok, direct} = F.prepare(@i, @t, e, {:fk5, p, :published_iau1980})
    assert_in_delta distance(F.position(direct, @r), result.state.position_km) * 1.0e6, 8.32, 0.05
  end

  test "1994 complementary terms begin at midnight UTC on 27 February 1997" do
    {:ok, p} = Parameters.new(@inputs)
    start = Date.diff(~D[1997-02-27], ~D[2000-01-01]) * 86400 - 43200

    for %{"utc" => utc, "gast" => expected} <- truth()["sidereal"] do
      e = Epoch.new!(utc, :utc)
      {:ok, %{matrix: {{c, s, _}, _, _}}} = F.prepare(@t, @p, e, {:fk5, p, :none})
      angle = :math.atan2(s, c)

      assert_in_delta :math.atan2(:math.sin(angle - expected), :math.cos(angle - expected)),
                      0,
                      1.2e-13

      {:ok, result} =
        F.transform(StateVector.new!(@r, @v, e, @t), @p, CentralBody.earth(), {:fk5, p, :none})

      assert result.evidence.equation_of_equinoxes.complementary_terms == utc >= start
    end
  end

  test "finals A and B bind offsets and slopes exclusively to IAU 1980" do
    bytes = File.read!("test/fixtures/fk5/finals1980.txt")
    e = Epoch.new!((53101 - 51544.5) * 86400, :utc)

    {:ok, ingested} =
      Orbital.Astro.ReferenceData.ingest(:finals1980, bytes, source: "USNO finals")

    assert ingested.report["columns"] == ~w(x y UT1-UTC dPsi dEps LOD)
    assert ingested.dataset.kind == "iers.eop.finals1980"

    for {set, x, y} <- [{:bulletin_a, -52.215, -3.846}, {:bulletin_b, -52.5, -4.0}] do
      {:ok, s} = Series.parse(bytes, format: :finals1980, column_set: set)
      {:ok, p, ev} = Series.sample(s, e)
      assert p.supplied.dpsi_mas == x and p.supplied.deps_mas == y
      refute Map.has_key?(p.supplied, :dx_mas)
      assert p.dx_rad == 0 and p.dy_rad == 0
      assert ev.status.celestial_pole == :absent and ev.status.fk5_pole == :observed
      assert ev.rates.dpsi_rad_s != 0
      {:ok, tl} = Timeline.prepare(s, Epoch.add(e, -1000), Epoch.add(e, 1000))

      {:ok, r} =
        F.transform(
          StateVector.new!(@r, @v, e, @g),
          @i,
          CentralBody.earth(),
          {:fk5, tl, :published_iau1980}
        )

      assert r.evidence.fk5_pole.source_product == :finals1980
      assert r.evidence.eop_source.status.fk5_pole == :observed
    end
  end

  test "graph and direct policies agree, including the EME2000 bias" do
    {:ok, p} = Parameters.new(@inputs)
    policy = {:fk5, p, :published_iau1980}
    ctx = %F.Context{earth: policy}
    epoch = Epoch.new!(134_509_888.386009, :utc)
    frames = [@g, Frame.earth_inertial_j2000(), @m, @t, @p, @i]

    for a <- frames, b <- frames, a != b do
      state = StateVector.new!(@r, @v, epoch, a)
      assert {:ok, graph} = F.transform(state, b, ctx)
      assert {:ok, direct} = F.transform(state, b, CentralBody.earth(), policy)
      assert graph.state == direct.state
      assert graph.evidence.sources.earth.model == :iau_1976_1980_fk5
      {:ok, inverse} = F.prepare(b, a, epoch, policy)
      {r, v} = F.apply(inverse, graph.state.position_km, graph.state.velocity_km_s)
      assert distance(r, @r) < 1.0e-10
      assert distance(v, @v) < 1.0e-13
    end
  end

  test "absent finals records and measured zero have different semantics" do
    bytes = File.read!("test/fixtures/earth_orientation/absent.txt")
    {:ok, s} = Series.parse(bytes, format: :finals1980)
    e = Epoch.new!((61458.5 - 51544.5) * 86400, :utc)
    assert {:ok, p, ev} = Series.sample(s, e)
    assert p.fk5 == nil and ev.status.fk5_pole == :absent
    assert Map.take(ev.rates, [:dx_rad_s, :dy_rad_s, :dpsi_rad_s, :deps_rad_s]) == %{}
    assert {:error, {:missing_frame_data, :fk5_pole_offsets}} = F.prepare(@m, @t, e, p)
    {:ok, q} = Parameters.new(%{@inputs | dpsi_mas: 0, deps_mas: 0}, %{dpsi_rad_s: 1.0e-12})
    assert Parameters.rates(q).dpsi_rad_s == 1.0e-12
    assert {:ok, _} = F.prepare(@m, @t, e, q)
  end

  test "absent offsets cannot silently become observed zeros" do
    {:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/observed_2024.txt"))
    e = Epoch.new!((60402 - 51544.5) * 86400, :utc)
    {:ok, p, _} = Series.sample(s, e)
    assert p.fk5 == nil

    for source <- [p, {:fk5, p, :published_iau1980}] do
      assert {:error, {:missing_frame_data, :fk5_pole_offsets}} = F.prepare(@m, @t, e, source)
      assert {:ok, _} = F.prepare(@g, @m, e, source)
    end

    assert {:ok, _} = F.prepare(@p, @i, e, {:fk5, p, :published_iau1980})
    assert {:error, _} = F.prepare(@t, @p, e, :model_only)

    for f <- [Frame.mod(), Frame.tod(), Frame.teme()],
        do: assert({:error, _} = F.prepare(f, @g, e, {:fk5, p, :none}))

    assert {:error, _} = Parameters.new(Map.delete(@inputs, :deps_mas))
  end

  test "Richardson derivative of position rotations on every edge and composed paths" do
    {:ok, s} = Series.parse(File.read!("test/fixtures/fk5/finals1980.txt"), format: :finals1980)
    e = Epoch.new!((53101.25 - 51544.5) * 86400, :utc)
    {:ok, tl} = Timeline.preflight(s, Epoch.add(e, -1000), Epoch.add(e, 1000), [])

    direct =
      for {a, b} <- [{@g, @m}, {@m, @t}, {@t, @p}, {@p, @i}, {@g, @p}, {@g, @i}, {@i, @t}],
          do: {a, b, {:fk5, tl, :published_iau1980}}

    for {a, b, policy} <- [{@i, @t, tl}, {@g, @p, tl}, {@g, @t, :model_only} | direct] do
      at = fn dt ->
        {:ok, r} = F.prepare(a, b, Epoch.add(e, dt), policy)
        r
      end

      mean = fn h ->
        {{x, y, z}, {d, j, f}, {g, i, k}} =
          Matrix.multiply(at.(h).matrix, Matrix.transpose(at.(-h).matrix))

        v = {f - i, g - z, y - d}
        n = Vector3.norm(v)
        Vector3.scale(v, :math.atan2(n, x + j + k - 1) / (2 * h * n))
      end

      expected = Vector3.scale(Vector3.subtract(Vector3.scale(mean.(300), 4), mean.(600)), 1 / 3)
      {x, y, z} = Vector3.subtract(at.(0).omega, expected)
      assert abs(x) < 1.0e-18 and abs(y) < 1.0e-18
      assert abs(z) < 1.5e-16
    end
  end
end
