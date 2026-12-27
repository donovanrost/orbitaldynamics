defmodule OrbitalDynamics.OpticalCrosslinkTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Link.{Capacity, Optical}

  defp track(radius, phase, inc, step) do
    n = :math.sqrt(398_600.4418 / :math.pow(radius, 3))

    rows =
      for t <- 0..12000//step do
        x = radius * :math.cos(n * t + phase)
        y = radius * :math.sin(n * t + phase)

        {t, x, y * :math.cos(inc), y * :math.sin(inc), -n * y, n * x * :math.cos(inc),
         n * x * :math.sin(inc)}
      end

    C.track(C.pack(rows))
  end

  defp budget do
    tx = %{power_w: 1, beam: {:gaussian, 1.5e-5}, efficiencies: %{path: 0.8}}

    rx = %{
      diameter_m: 0.1,
      obscuration: 0.1,
      efficiencies: %{path: 0.8},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{sun: {0.00465, 300}, moon: {0.0045, 0.01}, earth: 0.1}
    }

    link = %{
      wavelength_m: 1.55e-6,
      bias_rad: 2.0e-6,
      sigma_rad: 1.0e-6,
      compensation: {:tracking, 0.0001, 0}
    }

    modes =
      for {rate, threshold} <- [{1.0e9, 2.0e-9}, {2.0e9, 8.0e-9}, {4.0e9, 5.0e-7}],
          do: %{
            channel_bps: rate,
            net_fraction: 0.8,
            detector: {:curve, threshold},
            coding_db: 0,
            implementation_db: 0
          }

    Optical.prepare(tx, rx, link, modes, %{jitter: :mean, margin_db: 0})
  end

  defp volumes(m, radius, step) do
    sky = C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 380_000, 0}}])
    model = C.new!(height: 80)
    keys = Enum.uniq(Optical.columns(m, :ab) ++ Optical.columns(m, :ba))

    scan =
      C.scan(
        model,
        track(7000, 0, 0, step),
        track(radius, 0.2, if(radius == 7000, do: 1.2, else: 0), step),
        sky,
        columns: keys,
        acquisition_s: 4,
        chunk_steps: 237
      )

    for dir <- [:ab, :ba] do
      pass = Optical.evaluate(m, scan, direction: dir, columns: :all)
      assert length(pass.windows) == length(scan.windows)
      assert pass.windows == Optical.evaluate(m, scan, direction: dir).windows

      for i <- [0, div(pass.count, 3), pass.count - 1] do
        row = Optical.budget(m, C.at(scan, i), dir)
        for {k, x} <- C.at(pass, i), do: assert(x == Map.fetch!(row, k))
      end

      for w <- pass.windows do
        assert w.supported_bits == Capacity.supported_bits(w.segments)
        assert w.expected_bits <= w.supported_bits * 1.00000000001

        for s <- w.segments do
          assert s["starts_at_s"] >= w.usable_start_s and s["ends_at_s"] <= w.end_s
        end
      end

      Enum.sum(Enum.map(pass.windows, & &1.supported_bits))
    end
  end

  test "LEO–LEO and LEO–GEO duplex budgets agree with scalar rows and converge on finer grids" do
    m = budget()

    for r <- [7000, 42164] do
      coarse = volumes(m, r, 10)
      fine = volumes(m, r, 2)

      for {a, b} <- Enum.zip(coarse, fine) do
        assert b > 0
        assert_in_delta a, b, b * 0.0001
      end
    end
  end

  alias Orbital.Contacts.{Network, ContactPlanning.LinkCapacity}
  alias Orbital.Link.{PassCapacity, PassExample}

  defp walker(planes) do
    radius = 8000.0
    motion = :math.sqrt(398_600.4418 / radius ** 3)
    c = :math.cos(0.93)
    s = :math.sin(0.93)

    for p <- 0..(planes - 1), j <- 0..5, into: %{} do
      node = 2 * :math.pi() * p / planes
      cn = :math.cos(node)
      sn = :math.sin(node)

      rows =
        for t <- 0..600//10 do
          phase = motion * t + (j + p / planes) * :math.pi() / 3
          x = radius * :math.cos(phase)
          y = radius * :math.sin(phase)

          {t, cn * x - sn * c * y, sn * x + cn * c * y, s * y, -motion * (cn * y + sn * c * x),
           motion * (cn * c * x - sn * y), motion * s * x}
        end

      {"sc_#{6 * p + j + 1}", C.track(C.pack(rows))}
    end
  end

  defp constellation(planes) do
    tracks = walker(planes)
    sky = C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 380_000, 0}}])
    m = budget()
    model = C.new!(height: 80)
    scans = Map.new(C.fleet(model, tracks, sky, columns: Network.columns(m), concurrency: 2))

    for {{a, b}, scan} <- scans do
      dense = C.scan(model, tracks[a], tracks[b], sky, columns: Network.columns(m))

      for d <- [:ab, :ba] do
        assert Optical.evaluate(m, scan, direction: d).windows ==
                 Optical.evaluate(m, dense, direction: d).windows
      end
    end

    links = Network.optical(scans, m) |> Enum.to_list()
    caps = Map.new(Map.keys(tracks), &{&1, %{optical: 2, rf: 1}})
    {scans, links, caps}
  end

  test "physical six-satellite ring, directed propagation delays and hop counts" do
    {scans, links, caps} = constellation(1)
    assert map_size(scans) == 6

    for {_, scan} <- scans, i <- 0..60 do
      assert_in_delta C.at(scan, i).range_km, 8000, 1.0e-9
    end

    plan = Network.assign(links, caps)

    for i <- 1..5 do
      path = Network.path(plan, 20, "sc_#{i + 1}", ["sc_1"], processing_s: 0.001)
      assert path.hops == min(i, 6 - i)
      v = :math.sqrt(398_600.4418 / 8000) * :math.cos(:math.pi() / 6)
      delay = 8000 / (299_792.458 + if(i <= 3, do: v, else: -v))
      assert_in_delta path.latency_s, path.hops * (delay + 0.001), 1.0e-12
    end
  end

  test "Walker delta 18/3/1 with fixed in-plane neighbors, integrated RF and independent relay replay" do
    {scans, links, caps} = constellation(3)

    for {{a, b}, scan} <- scans do
      [i, j] = for "sc_" <> id <- [a, b], do: String.to_integer(id) - 1

      for k <- 0..(scan.count - 1) do
        row = C.at(scan, k)

        phase = fn n ->
          row.time_s * :math.sqrt(398_600.4418 / 8000 ** 3) +
            (rem(n, 6) + div(n, 6) / 3) * :math.pi() / 3
        end

        x = phase.(i)
        y = phase.(j)
        delta = (div(j, 6) - div(i, 6)) * 2 * :math.pi() / 3
        c = :math.cos(0.93)

        dot =
          :math.cos(delta) * (:math.cos(x) * :math.cos(y) + c * c * :math.sin(x) * :math.sin(y)) +
            c * :math.sin(delta) * :math.sin(x - y) + (1 - c * c) * :math.sin(x) * :math.sin(y)

        assert_in_delta row.range_km, 8000 * :math.sqrt(2 - 2 * dot), 1.0e-8
      end
    end

    assert map_size(scans) > 18

    allowed =
      for p <- 0..2, j <- 0..5, do: {"sc_#{p * 6 + j + 1}", "sc_#{p * 6 + rem(j + 1, 6) + 1}"}

    contact = PassExample.contact()

    pass =
      PassCapacity.build(
        contact,
        PassCapacity.prepare(PassExample.declaration(), PassExample.policy()),
        fn _ -> PassExample.geometry(500, 45) end,
        PassExample.source(),
        PassExample.controls()
      )

    bound = Map.put(contact, "downlink_pass_capacity", pass)
    assert_raise ArgumentError, fn -> Network.rf(bound) end
    rf = Network.rf(bound, range_km: 500)

    plan =
      Network.assign([rf | links], Map.put(caps, "gs_1", %{rf: 1}),
        fixed: allowed,
        acquisition_s: 2
      )

    actual =
      for e <- Network.timeline(plan),
          e.event == :make,
          e.kind == :optical,
          do: Enum.sort([e.a, e.b])

    assert Enum.sort(actual) == Enum.sort(for {a, b} <- allowed, do: Enum.sort([a, b]))

    route = %{
      source_spacecraft_id: "sc_3",
      relay_chain_spacecraft_ids: ["sc_2", "sc_1"],
      ground_station_id: "gs_1",
      ground_downlink_contact_id: "dl_1",
      release_s: 10,
      bits: 10000,
      latency_limit_s: 1
    }

    summary = LinkCapacity.relay_data_path_summary([route], network: plan)
    [row] = summary["rows"]

    [result] =
      Network.deliver(plan, [
        %{
          id: "flow",
          source: "sc_3",
          destinations: ["gs_1"],
          release_s: 10,
          bits: 10000,
          deadline_s: 600
        }
      ])

    assert row["delivered_bits"] == 10000
    assert row["latency_s"] == result.completion_latency_s
    assert row["hop_contact_ids"] == Enum.map(hd(result.bundles).hops, & &1.contact_id)
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(summary)

    assert Orbital.CampaignEvidence.Families.LinkCapacity.Summary.Report.normalize(summary) ==
             summary
  end

  test "RF point evidence supplies slant range and a single supported rate" do
    [budget | _] =
      File.read!("../orbital_campaign/test/fixtures/base_artifacts/downlink_link_budget.v1.json")
      |> JSON.decode!()

    contact = Map.put(budget["contact_binding"], "downlink_link_budget", budget)
    plan = Network.assign([Network.rf(contact)], %{"sc_1" => %{rf: 1}, "gs_1" => %{rf: 1}})
    assert [{100.0, 220.0, rate, light}] = Network.segments(plan, "dl_1")
    assert rate == budget["derived"]["supported_data_rate_bps"]
    assert light == 1000 / 299_792.458
  end
end
