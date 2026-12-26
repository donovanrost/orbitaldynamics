defmodule Orbital.OrbitData.CatalogOemTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.{Catalog, Ephemeris, TrajectoryProvider}
  alias Orbital.OrbitData.Catalog.CovariancePolicy
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.ReferenceData.Policy

  @header """
  CCSDS_OEM_VERS = 3.0
  CREATION_DATE = 2000-01-01T12:00:00Z
  ORIGINATOR = TEST
  """
  defp t(x), do: Epoch.new!(x, :utc)
  defp tag(x), do: String.trim_trailing(Orbital.Ccsds.Epoch.format(t(x)), "Z")
  defp pos(x), do: rem(x * x * 7 + 2, 13)
  defp vel(x), do: rem(x * 11, 9)

  defp arc(a, b, method \\ "HERMITE", degree \\ 3, offset \\ 0) do
    """
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 2000-001A
    CENTER_NAME = EARTH
    REF_FRAME = EME2000
    TIME_SYSTEM = UTC
    START_TIME = #{tag(a)}
    STOP_TIME = #{tag(b)}
    INTERPOLATION = #{method}
    INTERPOLATION_DEGREE = #{degree}
    META_STOP
    """ <> Enum.map_join(a..b, fn i -> "#{tag(i)} #{pos(i) + offset} 1 2 #{vel(i)} 3 4\n" end)
  end

  defp members(body, opts),
    do: [{"a", @header <> body, %{format: :oem, namespace: "OWNER", options: opts}}]

  defp ingest(body, opts \\ []), do: Catalog.ingest(members(body, opts), source: "test")

  defp row(body) do
    {:ok, s} = ingest(body)
    Catalog.entry(s, 0)
  end

  defp state(e, x) do
    assert {:ok, r} = Ephemeris.evaluate(e, t(x))
    r
  end

  # Neville recursion, or Newton interpolation on doubled nodes with
  # confluent divided differences and simultaneous Horner derivative.
  defp neville([x], _, f), do: f.(x)

  defp neville([a | rest] = xs, t, f) do
    b = List.last(xs)
    ((t - a) * neville(rest, t, f) + (b - t) * neville(Enum.drop(xs, -1), t, f)) / (b - a)
  end

  defp dd([x]), do: pos(x)
  defp dd([x, x]), do: vel(x)
  defp dd([x | rest] = xs), do: (dd(rest) - dd(Enum.drop(xs, -1))) / (List.last(xs) - x)

  defp oracle("HERMITE", xs, t) do
    nodes = Enum.flat_map(xs, &[&1, &1])

    Enum.reduce(length(nodes)..1//-1, {0, 0}, fn i, {p, v} ->
      dx = t - Enum.at(nodes, i - 1)
      {dd(Enum.take(nodes, i)) + dx * p, p + dx * v}
    end)
  end

  defp oracle(_, xs, t), do: {neville(xs, t, &pos/1), neville(xs, t, &vel/1)}

  test "independent polynomial windows include padding and bias odd counts later" do
    for {method, d, n} <- [
          {"HERMITE", 3, 2},
          {"HERMITE", 5, 3},
          {"HERMITE", 7, 4},
          {"LAGRANGE", 4, 5},
          {"LAGRANGE", 7, 8},
          {"LINEAR", 1, 2}
        ] do
      body =
        String.replace(
          arc(0, 10, method, d),
          "STOP_TIME =",
          "USEABLE_START_TIME = #{tag(0.1)}\nUSEABLE_STOP_TIME = #{tag(9.9)}\nSTOP_TIME ="
        )

      {:ephemeris, e} = row(body).orbit

      for x <- [0.1, 3.25, 4.75, 9.9] do
        first = min(max(trunc(x) - div(n, 2) + 1, 0), 11 - n)
        {p, v} = oracle(method, Enum.to_list(first..(first + n - 1)), x)
        s = state(e, x)
        assert_in_delta elem(s.position_km, 0), p, 1.0e-10 * (1 + abs(p))
        assert_in_delta elem(s.velocity_km_s, 0), v, 1.0e-10 * (1 + abs(v))
      end

      assert elem(state(e, 3).position_km, 0) == pos(3)
      assert {:error, {:outside_coverage, _}} = Ephemeris.evaluate(e, t(0))
    end
  end

  test "shared endpoint, inclusive isolated stop, gaps, creation age and replay" do
    body = arc(0, 2) <> arc(2, 4, "LINEAR", 1, 50) <> arc(6, 8)
    {:ok, s} = ingest(body)
    {:ok, entry} = Catalog.fetch(s, {"OWNER", "2000-001A"})
    {:ephemeris, e} = entry.orbit
    assert elem(state(e, 2).position_km, 0) == pos(2) + 50
    assert elem(state(e, 4).position_km, 0) == pos(4) + 50
    assert {:error, _} = Ephemeris.evaluate(e, t(5))
    assert {:ok, 1.0} = Catalog.age_days(entry, t(86400))

    {:ok, p} =
      Policy.parse(%{
        "catalog" => %{
          "element_age" => %{"max_days" => 0, "on_exceed" => "fail"},
          "ephemeris_age" => %{"max_days" => 4 / 86400, "on_exceed" => "warn"}
        }
      })

    assert {:ok, %{outcome: :pass}} = Catalog.assess(s, {t(0), t(4)}, p)
    assert {:ok, %{outcome: :warn}} = Catalog.assess(s, t(7), p)
    assert {:ok, %{outcome: :fail, coverage_gaps: [_]}} = Catalog.assess(s, {t(1), t(7)}, p)
    assert {:ok, ^s} = Catalog.replay(members(body, []), [source: "test"], s.lock)

    assert {:error, :catalog_lock_mismatch} =
             Catalog.replay(members(body <> "\n", []), [source: "test"], s.lock)

    plain = String.replace(arc(0, 2), ~r/INTERPOLATION.*\n/, "")
    {:ok, x} = ingest(plain, default: {:linear, 1})
    {:ok, y} = ingest(plain, default: {:hermite, 3})
    refute x.lock == y.lock
    assert x.report["counts"]["ephemeris"] == 1
  end

  defp cov(x, n),
    do:
      "EPOCH = #{tag(x)}\nCOV_REF_FRAME = RTN\n#{n}\n0 1\n0 0 1\n0 0 0 1\n0 0 0 0 1\n0 0 0 0 0 1\n"

  test "nearest supplied covariance remains at source epoch and never crosses a segment" do
    entry =
      row(
        arc(0, 5) <>
          "COVARIANCE_START\n" <> cov(1, 1) <> cov(3, 2) <> "COVARIANCE_STOP\n" <> arc(5, 7)
      )

    m = %{"model" => "require_supplied"}
    {:ok, p} = CovariancePolicy.parse(m)

    {:ok, q} =
      CovariancePolicy.parse(
        Map.put(m, "ephemeris", %{"rule" => "nearest", "max_offset_s" => 0.5})
      )

    refute p.digest == q.digest

    assert {:supplied,
            %{
              offset_s: -1.0,
              frame: "RTN",
              propagated: false,
              source_epoch: label,
              matrix: [[2.0 | _] | _]
            }} = Catalog.covariance(entry, p, t(2))

    assert label == tag(3)
    assert {:supplied, %{offset_s: 0.25}} = Catalog.covariance(entry, q, t(1.25))
    assert {:unavailable, :covariance_too_distant} = Catalog.covariance(entry, q, t(2))
    assert {:unavailable, :no_covariance} = Catalog.covariance(entry, p, t(5))
    assert {:error, _} = Catalog.covariance(entry, p, t(8))
  end

  test "located rejections and exclusion" do
    a = arc(0, 2)

    for body <- [
          a <> arc(1, 4),
          String.replace(a, tag(1), tag(0)),
          arc(0, 2, "HERMITE", 7),
          arc(0, 2, "HERMITE", 4),
          String.replace(a, "INTERPOLATION_DEGREE = 3\n", ""),
          String.replace(a, ~r/INTERPOLATION.*\n/, ""),
          a <> String.replace(arc(3, 5), "2000-001A", "B"),
          a <> String.replace(arc(3, 5), "UTC", "TAI"),
          String.replace(a, "UTC", "TDB"),
          String.replace(a, "EARTH", "MOON"),
          String.replace(a, "EME2000", "ICRF"),
          a <> "COVARIANCE_START\n" <> cov(1, -1) <> "COVARIANCE_STOP\n"
        ] do
      assert {:error, {:invalid_snapshot, %{"errors" => [%{"member" => "a", "segment" => _}]}}} =
               ingest(body)
    end

    assert {:error,
            {:invalid_snapshot, %{"errors" => [%{"segment" => 1, "previous_segment" => 0}]}}} =
             ingest(a <> arc(1, 4))

    assert {:ok, %{count: 0}} =
             Catalog.ingest(members(a <> arc(1, 4), []),
               source: "test",
               on_record_error: :exclude
             )
  end

  test "UTC leap label and uniform scale conversions" do
    body =
      arc(0, 2, "LINEAR", 1)
      |> String.replace(tag(0), "2016-12-31T23:59:59")
      |> String.replace(tag(1), "2016-12-31T23:59:60")
      |> String.replace(tag(2), "2017-01-01T00:00:00")

    {:ephemeris, e} = row(body).orbit
    {:ok, start} = Orbital.Ccsds.Epoch.to_tai("2016-12-31T23:59:59")
    assert {:ok, s} = Ephemeris.evaluate(e, Epoch.add(start, 1))
    assert elem(s.position_km, 0) == pos(1)

    for scale <- [:tai, :tt, :gps] do
      {:ephemeris, e} =
        row(String.replace(arc(0, 2), "UTC", String.upcase(to_string(scale)))).orbit

      {:ok, q} = Epoch.convert(Epoch.new!(1, scale), :tai)
      assert {:ok, s} = Ephemeris.evaluate(e, q)
      assert elem(s.position_km, 0) == pos(1)
    end
  end

  test "XML preserves aliases, separates age limits and binds missing-covariance rules" do
    {:ok, msg} =
      Orbital.Ccsds.Oem.decode(@header <> String.replace(arc(0, 3), "2000-001A", "2020-001A"))

    {:ok, xml} = Orbital.Ccsds.Oem.encode(msg, format: :xml)
    tle = File.read!(Application.app_dir(:orbital_orbit_data, "priv/catalog/alpha.tle"))
    gp = {"a", tle, %{format: :tle, namespace: "SATCAT"}}

    {:ok, s} =
      Catalog.ingest([gp, {"b", xml, %{format: :oem, primary: {"OWNER", "001"}}}], source: "test")

    assert [_, entry] = Catalog.by_alias(s, {"COSPAR", "2020-001A"})
    assert entry.id == {"OWNER", "001"}

    assert {:error, {:invalid_snapshot, %{"errors" => [%{"reason" => "duplicate_primary"}]}}} =
             Catalog.ingest([gp, {"b", xml, %{format: :oem, primary: {"SATCAT", 100_000}}}],
               source: "test"
             )

    {:ok, policy} =
      Policy.parse(%{
        "catalog" => %{
          "element_age" => %{"max_days" => 1, "on_exceed" => "warn"},
          "ephemeris_age" => %{"max_days" => 0, "on_exceed" => "fail"}
        }
      })

    assert {:ok, %{outcome: :fail, exceedances: [%{kind: :element_age}, %{kind: :ephemeris_age}]}} =
             Catalog.assess(s, t(1), policy)

    {:ok, gp_rules} =
      CovariancePolicy.parse(%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v2"})

    assert {:unsupported, :not_gp_elements} = Catalog.covariance(entry, gp_rules, t(1))

    {:ok, constant} =
      CovariancePolicy.parse(%{
        "model" => "constant_rtn_position_sigma",
        "model_id" => "test",
        "units" => "km",
        "sigma_rtn" => [1, 2, 3]
      })

    assert {:assumed, %{matrix_km2: [[1, 0, 0], [0, 4, 0], [0, 0, 9]]}} =
             Catalog.covariance(entry, constant, t(1))

    assert {:error, _} = Catalog.covariance(entry, constant, t(4))
  end

  test "aligned cubic agrees with trajectory provider" do
    body = arc(0, 3)
    {:ephemeris, e} = row(body).orbit
    times = [0, 0.5, 1, 1.5, 2, 2.5, 3]

    assert {:ok, states, _} =
             TrajectoryProvider.evaluate(
               %{"source" => @header <> body},
               %{epoch: t(0), duration: 3, step: 0.5},
               times
             )

    assert states == Enum.map(times, &state(e, &1))
  end
end
