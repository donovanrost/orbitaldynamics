defmodule Orbital.OrbitData.CatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData.Policy
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Catalog
  alias Orbital.OrbitData.Catalog.CovariancePolicy
  alias Orbital.Ccsds.{Omm, Opm}

  defp bytes(file),
    do: File.read!(Application.app_dir(:orbital_orbit_data, "priv/catalog/" <> file))

  defp load(b, fmt, extra \\ %{}),
    do:
      Catalog.ingest([{"input", b, Map.merge(%{format: fmt, namespace: "SATCAT"}, extra)}],
        source: "test"
      )

  test "pinned example keeps source frames, leading zeros, aliases and both GP identifiers" do
    assert {:ok, s} = Catalog.bundled()
    assert s.report["counts"] == %{"absent" => 2, "supplied" => 1, "sgp4" => 2, "state" => 1}
    assert {:ok, %{orbit: {:sgp4, _}, format: :tle}} = Catalog.fetch(s, {"SATCAT", 100_000})
    assert {:ok, mean} = Catalog.fetch(s, {"SATCAT", 123_456_789})
    assert [^mean] = Catalog.by_alias(s, {"COSPAR", "2020-002B"})
    assert {:ok, state} = Catalog.fetch(s, {"EXAMPLE", "00017"})
    assert {:state, v} = state.orbit
    assert v.position_km == {7000, 0, 0}
    assert {:supplied, cov} = state.covariance
    assert cov.frame == "RTN" and cov.epoch == v.epoch and v.epoch.scale == :tai
    assert cov.matrix |> List.last() |> List.last() == 0.000001
    assert cov.units["velocity_velocity"] == "km**2/s**2"
  end

  test "every absent input stays unavailable unless a model is declared" do
    {:ok, p} = CovariancePolicy.parse(%{"model" => "require_supplied"})

    for i <- 1..64 do
      assert {:ok, s} = load(String.replace(bytes("mean.omm"), "123456789", to_string(i)), :omm)
      e = elem(s.entries, 0)
      assert e.covariance == :absent
      assert Catalog.covariance(e, p, e.epoch) == {:unavailable, :no_covariance}
    end
  end

  test "constant RTN position sigma at query epoch has an explicit model identity" do
    m = %{
      "model" => "constant_rtn_position_sigma",
      "model_id" => "example",
      "units" => "km",
      "sigma_rtn" => [1, 2, 3]
    }

    assert {:ok, p} = CovariancePolicy.parse(m)

    assert {:ok, ^p} =
             m |> Map.to_list() |> Enum.reverse() |> Map.new() |> CovariancePolicy.parse()

    {:ok, s} = Catalog.bundled()
    e = elem(s.entries, 0)
    q = Epoch.shift(e.epoch, -86400)
    assert {:assumed, a} = Catalog.covariance(e, p, q)
    assert a.matrix_km2 == [[1, 0, 0], [0, 4, 0], [0, 0, 9]]
    assert a.element_age_days == -1 and a.model_digest == p.digest and a.query_epoch == q
    assert a.frame == :rtn_of_object_at_query_epoch
    provided = elem(s.entries, 2)
    assert Catalog.covariance(provided, p, q) == provided.covariance

    for invalid <- [[0, 1, 1], [-1, 2, 3], [1, 2], ["1", 1, 1], [1.0e308, 1, 1]] do
      assert {:error, _} = CovariancePolicy.parse(%{m | "sigma_rtn" => invalid})
    end
  end

  test "OMM covariance retained in KVN and XML, with source frame default" do
    {:ok, opm} = Opm.decode(bytes("state.opm"))
    {:ok, omm} = Omm.decode(bytes("mean.omm"))
    [seg] = omm.segments
    [cov] = hd(opm.segments).covariances
    msg = %{omm | segments: [%{seg | covariances: [%{cov | cov_ref_frame: nil}]}]}

    for format <- [:kvn, :xml] do
      {:ok, wire} = Omm.encode(msg, format: format)
      assert {:ok, s} = load(wire, :omm)
      e = elem(s.entries, 0)
      assert {:supplied, c} = e.covariance
      assert c.attached_to_mean_elements and c.frame == "TEME" and c.epoch == e.epoch
      assert Enum.at(c.matrix, 0) == [1, 0, 0, 0, 0, 0]
    end
  end

  test "record and document errors retain locations and unsupported covariance never becomes absent" do
    opm = bytes("state.opm")

    for {from, to, field} <- [
          {"EARTH", "MARS", "CENTER_NAME"},
          {"GCRF", "UNKNOWN", "REF_FRAME"},
          {"TAI", "UT1", "TIME_SYSTEM"},
          {"= RTN", "= XYZ", "COV_REF_FRAME"},
          {"CX_X = 1", "CX_X = -1", "covariance_matrix.numerical_support"},
          {"CX_X = 1", "CX_X = 1.0E32", "covariance_matrix.CX_X"},
          {"CX_X = 1", "CX_X = 1 [m**2]", "CX_X"},
          {"CX_X = 1\n", "", "CX_X"}
        ] do
      assert {:error, {:invalid_snapshot, r}} =
               load(String.replace(opm, from, to), :opm, %{namespace: "COSPAR"})

      assert [%{"field" => ^field, "member" => "input"}] = r["errors"]
      assert r["accepted"] == 0
    end

    for {from, to, field} <- [
          {"2020-002B", "not-a-designator", "OBJECT_ID"},
          {"= SGP4", "= DSST", "MEAN_ELEMENT_THEORY"}
        ] do
      assert {:error, {:invalid_snapshot, r}} =
               load(String.replace(bytes("mean.omm"), from, to), :omm)

      assert [%{"level" => "record", "record" => 0, "field" => ^field}] = r["errors"]
    end

    assert {:error, {:invalid_snapshot, r}} = load("nonsense", :omm)
    assert [%{"level" => "member"}] = r["errors"]
    d = %{format: :tle, namespace: "SATCAT"}
    member = {"both", bytes("alpha.tle") <> "2 bad\n", d}
    assert {:ok, s} = Catalog.ingest([member], source: "x", on_record_error: :exclude)
    assert s.report["accepted"] == 1 and s.report["error_count"] == 1

    assert [%{"record" => 1, "line" => 4, "columns" => [1, 2], "field" => "line1"}] =
             s.report["errors"]
  end

  test "Alpha-5 extremes and reserved letters follow the TLE reader" do
    for {token, id} <- [{"A0000", 100_000}, {"Z9999", 339_999}] do
      assert {:ok, s} =
               load(String.replace(bytes("alpha.tle"), "A0000", token), :tle, %{
                 options: [checksum: :record]
               })

      assert {:ok, _} = Catalog.fetch(s, {"SATCAT", id})
    end

    for token <- ["I0000", "O0000"] do
      assert {:error, {:invalid_snapshot, r}} =
               load(String.replace(bytes("alpha.tle"), "A0000", token), :tle, %{
                 options: [checksum: :record]
               })

      assert [%{"field" => "catalog_number", "line" => 2}] = r["errors"]
    end
  end

  test "declarations, collisions and replay are deterministic" do
    b = bytes("mean.omm")
    d = %{format: :omm, namespace: "EXAMPLE"}
    a = {"a", b, d}
    z = {"z", b, %{format: :omm, primary: {"OTHER", "00017"}}}
    assert {:ok, s} = Catalog.ingest([z, a], source: "test")
    assert {:ok, ^s} = Catalog.replay([a, z], [source: "test"], s.lock)

    assert Enum.map(Catalog.by_alias(s, {"COSPAR", "2020-002B"}), & &1.id) == [
             {"EXAMPLE", "123456789"},
             {"OTHER", "00017"}
           ]

    assert length(s.report["alias_collisions"]) == 1

    for changed <- [{"a", b <> "\n", d}, {"a", b, %{d | namespace: "DIFFERENT"}}] do
      assert {:error, :catalog_lock_mismatch} =
               Catalog.replay([z, changed], [source: "test"], s.lock)
    end

    assert {:error, :catalog_lock_mismatch} =
             Catalog.replay(
               [a, {"z", b, %{format: :omm, primary: {"OTHER", "17"}}}],
               [source: "test"],
               s.lock
             )

    for b2 <- [b, String.replace(b, "14.5", "13.5")] do
      assert {:error, {:invalid_snapshot, r}} =
               Catalog.ingest([a, {"z", b2, d}], source: "t", on_record_error: :exclude)

      assert [%{"reason" => "duplicate_primary"}] = r["errors"]
    end

    for bad <- [
          %{format: :omm},
          %{format: :omm, namespace: "bad"},
          %{format: :omm, primary: {"COSPAR", "x"}}
        ] do
      assert {:error, {:invalid_member_declaration, "x"}} =
               Catalog.ingest([{"x", b, bad}], source: "t")
    end

    t = bytes("alpha.tle")
    assert {:ok, s} = load(t, :tle)

    assert {:error, :catalog_lock_mismatch} =
             Catalog.replay(
               [{"input", t, %{format: :tle, namespace: "SATCAT", options: [trailing: :keep]}}],
               [source: "test"],
               s.lock
             )
  end

  test "collections of single-object OMMs exceed the descriptor provenance map limit" do
    b = bytes("mean.omm")

    members =
      for i <- 1..2050 do
        id = Integer.to_string(i)
        {id <> ".omm", b, %{format: :omm, primary: {"PROVIDER", id}}}
      end

    assert {:ok, s} = Catalog.ingest(members, source: "test")
    assert s.report["accepted"] == 2050 and length(s.report["members"]) == 2050

    assert s.dataset.provenance["declarations_sha256"] ==
             s.lock["selection"]["declarations_sha256"]
  end

  test "permitted TLE checksum mismatches retain their diagnostics" do
    bad = bytes("alpha.tle") |> String.replace("    13\n", "    19\n")
    assert {:ok, s} = load(bad, :tle, %{options: [checksum: :record]})

    assert [
             %{
               "record" => 0,
               "line" => 2,
               "reason" => "checksum_mismatch",
               "expected" => 3,
               "actual" => 9
             }
           ] = s.report["warnings"]
  end

  test "signed ages use TAI across UTC leaps, with strict exceedance in either direction" do
    {:ok, s} = load(bytes("mean.omm") |> String.replace("2024-01-02", "2016-12-31"), :omm)
    e = elem(s.entries, 0)
    assert {:ok, days} = Catalog.age_days(e, Epoch.shift(e.epoch, 86400))
    assert_in_delta days, 86401 / 86400, 1.0e-12

    for scale <- [:gps, :tt, :tai, :utc], action <- ["warn", "fail"] do
      {:ok, p} =
        Policy.parse(%{
          "catalog" => %{"element_age" => %{"max_days" => 1, "on_exceed" => action}}
        })

      origin = Epoch.convert!(e.epoch, :tai)
      from = Epoch.convert!(Epoch.shift(origin, -86400), scale)
      assert {:ok, %{outcome: :pass, min_days: -1.0}} = Catalog.assess(s, {from, e.epoch}, p)
      assert {:ok, r} = Catalog.assess(s, {Epoch.shift(origin, -86401), e.epoch}, p)
      assert to_string(r.outcome) == action and r.over_limit == 1
      assert [%{id: %{"namespace" => "SATCAT", "value" => 123_456_789}}] = r.exceedances
    end
  end
end
