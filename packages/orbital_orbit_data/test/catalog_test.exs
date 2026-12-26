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

    assert Orbital.Artifact.Encoding.content_digest(s.lock) ==
             "10349887052a00dc59f7ad0e88ab392ce8ddabaaed6e0be2ff9ea0c0ff256be8"

    assert Catalog.size(s) == Enum.count(s)
    assert Catalog.ids(s) == Enum.map(s, & &1.id)
    assert Enum.slice(s, 0..2//2) == [Catalog.entry(s, 0), Catalog.entry(s, 2)]
    assert Enum.take(s, 1) == [Catalog.entry(s, 0)]
    assert_raise ArgumentError, fn -> Catalog.entry(s, -1) end
    assert_raise ArgumentError, fn -> Catalog.entry(s, 3) end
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

    :rand.seed(:exsss, {19, 23, 31})

    for _ <- 1..96 do
      {fmt, b, cov?} =
        Enum.random([
          {:tle, bytes("alpha.tle"), false},
          {:omm, bytes("mean.omm"), false},
          {:opm, bytes("state.opm"), true},
          {:opm, hd(String.split(bytes("state.opm"), "COV_REF_FRAME")), false}
        ])

      ns = if fmt == :opm, do: "EXAMPLE", else: "SATCAT"
      assert {:ok, s} = load(b, fmt, %{namespace: ns})
      e = Catalog.entry(s, 0)
      query = Epoch.add(Catalog.Entry.epoch(e), :rand.uniform(100_000) - 50000)

      if cov? do
        assert {:supplied, _} = Catalog.covariance(e, p, query)
      else
        assert e.covariance == :absent
        assert Catalog.covariance(e, p, query) == {:unavailable, :no_covariance}
      end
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
    e = Catalog.entry(s, 0)
    q = Epoch.add(Catalog.Entry.epoch(e), -86400)
    assert {:assumed, a} = Catalog.covariance(e, p, q)
    assert a.matrix_km2 == [[1, 0, 0], [0, 4, 0], [0, 0, 9]]
    assert a.element_age_days == -1 and a.model_digest == p.digest and a.query_epoch == q
    assert a.frame == :rtn_of_object_at_query_epoch
    provided = Catalog.entry(s, 2)
    assert Catalog.covariance(provided, p, q) == provided.covariance

    for invalid <- [[0, 1, 1], [-1, 2, 3], [1, 2], ["1", 1, 1], [1.0e308, 1, 1]] do
      assert {:error, _} = CovariancePolicy.parse(%{m | "sigma_rtn" => invalid})
    end
  end

  test "calibrated GP covariance records element and query epochs only within the sampled envelope" do
    {:ok, policy} =
      CovariancePolicy.parse(%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v2"})

    omm =
      bytes("mean.omm")
      |> String.replace("14.5", "15.3")
      |> String.replace("INCLINATION = 50", "INCLINATION = 90")
      |> String.replace("0.002", "0.001")

    {:ok, catalog} = load(omm, :omm)
    e = Catalog.entry(catalog, 0)
    t = Catalog.Entry.epoch(e)

    assert {:assumed, %{element_epoch: ^t, day_bin: 1, age_s: 86400.0}} =
             Catalog.covariance(e, policy, Epoch.add(t, 86400))

    assert {:unsupported, :outside_calibrated_age} =
             Catalog.covariance(e, policy, Epoch.add(t, 8 * 86400))

    {:ok, bundled} = Catalog.bundled()

    assert {:unsupported, :no_independent_age_calibration} =
             Catalog.covariance(Catalog.entry(bundled, 0), policy, t)

    state = Catalog.entry(bundled, 2)

    assert {:unsupported, :not_gp_elements} =
             Catalog.covariance(%{state | covariance: :absent}, policy, t)
  end

  test "navigation replay requires a verified signed bin and carries fit support" do
    {:ok, policy} =
      CovariancePolicy.parse(%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v2"})

    for {motion, inc, cell, days} <- [
          {"1.8623", "55", "beidou_meo", [-7]},
          {"1.0027", "1", "beidou_geo", [-7, -6]}
        ] do
      omm =
        bytes("mean.omm")
        |> String.replace("14.5", motion)
        |> String.replace("INCLINATION = 50", "INCLINATION = " <> inc)
        |> String.replace("0.002", "0.001")

      {:ok, catalog} = load(omm, :omm)
      entry = Catalog.entry(catalog, 0)
      t = Catalog.Entry.epoch(entry)

      for day <- -8..8 do
        result = Catalog.covariance(entry, policy, Epoch.add(t, day * 86400))

        if day in days do
          assert {:assumed,
                  %{
                    cell: ^cell,
                    day_bin: ^day,
                    ci95_rtn_km: [_, _, _],
                    n_samples: n,
                    n_element_sets: sets,
                    n_satellites: satellites
                  }} = result

          assert n >= sets and sets >= 200 and satellites >= 3
        else
          assert {:unsupported, :outside_calibrated_age} = result
        end
      end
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
      e = Catalog.entry(s, 0)
      assert {:supplied, c} = e.covariance

      assert c.attached_to_mean_elements and c.frame == "TEME" and
               c.epoch == Catalog.Entry.epoch(e)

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

  test "combined NDM assigns message indices and reports other message families" do
    {:ok, mean} = Omm.decode(bytes("mean.omm"))
    {:ok, state} = Opm.decode(bytes("state.opm"))

    xml = fn codec, msg ->
      {:ok, text} = codec.encode(msg, format: :xml)
      Regex.replace(~r/<\?xml[^?]*\?>/, text, "")
    end

    a = xml.(Omm, mean)
    b = String.replace(a, "123456789", "123456788")
    doc = "<ndm>" <> a <> xml.(Opm, state) <> b <> "</ndm>"
    assert {:error, {:invalid_snapshot, r}} = load(doc, :omm)
    assert [%{"reason" => "unexpected_message", "record" => 1}] = r["errors"]

    assert {:ok, s} =
             Catalog.ingest([{"mixed", doc, %{format: :omm, namespace: "SATCAT"}}],
               source: "test",
               on_record_error: :exclude
             )

    assert {:ok, %{record: 2}} = Catalog.fetch(s, {"SATCAT", 123_456_788})

    assert {:error, {:invalid_snapshot, r}} =
             Catalog.ingest([{"mixed", doc, %{format: :omm, primary: {"EX", "1"}}}],
               source: "test"
             )

    assert [%{"reason" => "ambiguous_primary"}] = r["errors"]
  end

  test "free-text CCSDS object ids produce located warnings and retain their primary" do
    for {fmt, file, id} <- [{:opm, "state.opm", "2020-003C"}, {:omm, "mean.omm", "2020-002B"}] do
      assert {:ok, s} =
               load(String.replace(bytes(file), id, "UNASSIGNED"), fmt, %{namespace: "EXAMPLE"})

      assert [
               %{
                 "member" => "input",
                 "record" => 0,
                 "value" => "UNASSIGNED",
                 "reason" => "non_designator_object_id"
               }
             ] = s.report["warnings"]

      assert Catalog.entry(s, 0).aliases == []
    end
  end

  test "long TLE names do not retain the source member" do
    name = String.duplicate("X", 192)

    member =
      String.replace(bytes("alpha.tle"), "SYNTHETIC A", name) <>
        String.duplicate("# padding\n", 10000)

    assert {:ok, s} = load(member, :tle)
    {:sgp4, e} = Catalog.entry(s, 0).orbit
    assert e.object_name == name
    assert :binary.referenced_byte_size(e.object_name) == byte_size(name)
    assert s.dataset.version == nil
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
    ids = Catalog.ids(s)

    for {id, row} <- Enum.with_index(ids) do
      assert {:ok, ^row} = Catalog.row(s, id)
    end

    assert Enum.map(Catalog.by_alias(s, {"COSPAR", "2020-002B"}), & &1.id) == ids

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

  test "exact age bounds agree with a full scan across tied fractional extrema" do
    {:ok, unlimited} = Policy.parse(%{})

    {:ok, limited} =
      Policy.parse(%{"catalog" => %{"element_age" => %{"max_days" => 1, "on_exceed" => "warn"}}})

    assert {:ok, empty} =
             Catalog.ingest([{"bad", "bad", %{format: :omm, namespace: "SATCAT"}}],
               source: "test",
               on_record_error: :exclude
             )

    assert {:ok, %{count: 0, min_days: nil, max_days: nil, outcome: :pass, exceedances: []}} =
             Catalog.assess(empty, Epoch.new!(0, :tai), limited)

    members =
      for {day, i} <- Enum.with_index([4, 1, 2, 4, 1]) do
        name = to_string(i)

        data =
          String.replace(
            bytes("mean.omm"),
            "2024-01-02T00:00:00",
            "2024-01-0#{day}T00:00:00.123456789012345"
          )

        {name, data, %{format: :omm, primary: {"LOCAL", name}}}
      end

    {:ok, s} = Catalog.ingest(members, source: "test")
    t = Catalog.entry(s, 2).tai_epoch
    start = Epoch.add(t, -1, 999_999_999_999_999)
    stop = Epoch.add(t, 0, 1_000_000_000)

    rows =
      for e <- s,
          do: %{
            id: Catalog.Identity.json(e.id),
            min_days: Epoch.diff(start, e.tai_epoch) / 86400,
            max_days: Epoch.diff(stop, e.tai_epoch) / 86400
          }

    exceeded = Enum.filter(rows, &(max(abs(&1.min_days), abs(&1.max_days)) > 1))
    assert length(exceeded) == 4

    for {policy, expected} <- [{unlimited, []}, {limited, exceeded}] do
      assert {:ok, report} = Catalog.assess(s, {start, stop}, policy)
      assert report.min_days === Enum.min(Enum.map(rows, & &1.min_days))
      assert report.max_days === Enum.max(Enum.map(rows, & &1.max_days))
      assert report.exceedances === expected
    end
  end

  test "signed ages use TAI across UTC leaps, with strict exceedance in either direction" do
    {:ok, s} = load(bytes("mean.omm") |> String.replace("2024-01-02", "2016-12-31"), :omm)
    e = Catalog.entry(s, 0)
    assert {:ok, days} = Catalog.age_days(e, Epoch.add(Catalog.Entry.epoch(e), 86400))
    assert_in_delta days, 86401 / 86400, 1.0e-12

    for scale <- [:gps, :tt, :tai, :utc], action <- ["warn", "fail"] do
      {:ok, p} =
        Policy.parse(%{
          "catalog" => %{"element_age" => %{"max_days" => 1, "on_exceed" => action}}
        })

      origin = Epoch.convert!(Catalog.Entry.epoch(e), :tai)
      from = Epoch.convert!(Epoch.add(origin, -86400), scale)

      assert {:ok, %{outcome: :pass, min_days: -1.0}} =
               Catalog.assess(s, {from, Catalog.Entry.epoch(e)}, p)

      assert {:ok, r} =
               Catalog.assess(s, {Epoch.add(origin, -86401), Catalog.Entry.epoch(e)}, p)

      assert to_string(r.outcome) == action and r.over_limit == 1
      assert [%{id: %{"namespace" => "SATCAT", "value" => 123_456_789}}] = r.exceedances
    end
  end
end
