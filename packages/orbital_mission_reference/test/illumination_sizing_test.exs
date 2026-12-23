defmodule Orbital.MissionReference.IlluminationSizingTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionReference.IlluminationSizing, as: Sizing
  alias Sizing.{Source, Statistics}
  alias Orbital.MissionReference.{ReferenceMission, ConstellationScaling}
  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Native.KernelV8

  defp named(shell), do: %{"id" => shell["id"], "design" => %{"shells" => [shell]}}

  test "credit needs both endpoints, weights the tail and never bridges a gap" do
    sample = fn t, n -> {t, {n, n, 3, 1.0, 0, false}} end
    first = Statistics.component([sample.(0, 1), sample.(10, 3), sample.(10.25, 2)], true)
    second = Statistics.component([sample.(35, 0), sample.(40, 1)], false)
    assert {_, %{3 => 10.25}, _} = first
    assert {_, %{0 => 5}, _} = second
    row = %{"status" => "unreachable", "required_prefix" => :null}
    rejected = %{"status" => "rejected", "required_prefix" => :null}

    band =
      Statistics.band(
        [%{components: [first, second], row: row}, %{components: [], row: rejected}],
        3,
        [2]
      )

    assert band["curve"] == [[2, 0.0], [3, 10.25 / 15.25]]
    assert band["required_prefix"] == :null
    assert band["unreachable"] == 1 and band["rejected"] == 1
  end

  test "January terrestrial Sun and dawn/dusk agree with the pinned provider" do
    alias Orbital.MissionReference.IlluminationSizing.Source
    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    alias Orbital.Astro.SphericalScene
    alias Orbital.Foundation.{Epoch, Arguments, Vector3}
    alias Orbital.MissionReference.ReferenceMission.ServiceProfile
    alias Orbital.MissionReference.ReferenceMission.Coverage
    day = Source.day(Source.table(), "2026-01-01")
    {:ok, d} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    errors =
      for i <- 0..96 do
        t = day.epoch + 900 * i
        {:ok, env} = CachedEnvironment.at(Epoch.new!(t, :utc), d)
        x = SphericalScene.fixed(env, Arguments.unit!(env.sun_direction, "sun"))
        y = elem(Source.frame(day, t), 0)
        :math.atan2(Vector3.norm(Vector3.cross(x, y)), Vector3.dot(x, y)) * 180 / :math.pi()
      end

    qs =
      for lat <- [-38, 0, 50] do
        %{
          "model" => "illumination",
          "duration_s" => 1,
          "starts_at_s" => day.epoch,
          "ends_at_s" => day.epoch + 86400,
          "target" => %{
            "id" => "site-#{lat}",
            "latitude_deg" => lat,
            "longitude_deg" => 0,
            "altitude_km" => 0,
            "minimum_elevation_deg" => 45
          },
          "parameters" => %{"minimum_elevation_deg" => 45, "site_service" => %{}}
        }
      end

    m = %{"requests" => qs, "epoch_s" => day.epoch, "duration_s" => 86400}
    mix = [{"lighting-10", 1}]
    pinned = ServiceProfile.resolve!(m, 7300, mix)

    season =
      ServiceProfile.resolve!(
        m,
        7300,
        mix,
        [],
        &Coverage.resolve!(&1, &2, &3, fn t -> elem(Source.frame(day, t), 0) end)
      )

    edges = fn m ->
      for q <- m["requests"],
          [a, b] <- q["parameters"]["site_service"]["coverage"]["intervals"],
          t <- [a, b],
          do: t
    end

    assert Enum.max(errors) < 0.00033
    assert length(edges.(season)) == 12
    assert Enum.max(Enum.zip_with(edges.(pinned), edges.(season), &abs(&1 - &2))) < 0.12
  end

  test "reject invalid controls before native evaluation" do
    shell = Sizing.terminator("dawn", 561, 3, 12, 5)

    for opts <- [[step_s: 0], [mirrors_m: [-1]], [sites: []], [elevation_deg: 90], [workers: 0]] do
      assert_raise ArgumentError, fn -> Sizing.run!([named(shell)], opts) end
    end
  end

  describe "native sweep" do
    @describetag :integration
    setup do
      unless Illumination.Native.available() do
        dir = Path.expand("../orbital_reflector/native/illumination")
        {_, 0} = System.cmd(dir <> "/build", [], stderr_to_stdout: true)
        Illumination.Native.load!(dir <> "/target/release/liborbital_illumination")
      end

      :ok
    end

    test "seasonal reports include independent state checks, monotone prefixes and rejection evidence" do
      shell = Sizing.terminator("dawn", 888.3, 21, 128, 5)

      opts = [
        dates: ["2026-06-21"],
        sites: [[0, 0], [90, 0]],
        mirrors_m: [54],
        profiles: ["lighting-10"],
        trace: [[0, 0]]
      ]

      report = Sizing.run!([named(shell)], opts)
      assert report == Sizing.run!([named(shell)], [workers: 1] ++ opts)

      assert Orbital.Artifact.Encoding.content_digest(Map.delete(report, "sha256")) ==
               report["sha256"]

      [point, polar] = report["points"]
      assert polar["rejected"] == 1 and polar["required_prefix"] == :null
      assert point["required_prefix"] in 1..2688
      assert Enum.all?(point["state_error_m"], fn {_, v} -> v < 0.001 end)
      fractions = Enum.map(point["curve"], &List.last/1)
      assert Enum.sort(fractions) == fractions
      assert List.last(fractions) == 1
      assert Enum.all?(hd(point["sites"])["components"], &(length(&1["series"]) == 361))
    end

    test "gapped mixed inclinations use the global rank and the matching arc" do
      a = %{"raan_deg" => 180, "count" => 3, "phase_deg" => 0}
      b = %{"raan_deg" => 0, "inclination_deg" => "sso", "phases_deg" => [300, 0, 95]}

      shell = %{
        "type" => "planes",
        "id" => "mixed",
        "altitude_km" => 561,
        "inclination_deg" => 53,
        "planes" => [a, b],
        "missing" => [[0, 2]]
      }

      opts = [
        dates: ["2026-06-21"],
        sites: [[0, 0], [20, 0]],
        mirrors_m: [54],
        profiles: ["lighting-10"]
      ]

      report = Sizing.run!([named(shell)], opts)
      assert report == Sizing.run!([named(shell)], [workers: 1] ++ opts)
      assert [%{"classes" => [_, _], "expansion_sha256" => digest}] = report["expansions"]
      day = Source.day(Source.table(), hd(opts[:dates]))
      {fleet, _} = Source.fleet(named(shell)["design"], day, {%{}, %{}})
      assert fleet.evidence["expansion_sha256"] == digest
      assert fleet.count == 5
      assert Enum.all?(fleet.errors, fn {_, v} -> v < 0.001 end)

      # At the node only the second ranked member is overhead. Compare a
      # direct single-member evaluation to the interleaved two-arc result.
      r = 6378.137

      site =
        Source.pack([
          1,
          0,
          0,
          r,
          0,
          0,
          r,
          0.00465,
          1361,
          1,
          0.9,
          0.64,
          45,
          0.2665,
          0,
          89.9,
          0,
          2,
          0.001
        ])

      frame = Source.pack([0, 0, 1, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1])
      eval = fn arcs, rows -> KernelV8.sizing(arcs, rows, frame, site, [54.0]) end

      assert [[{1, 1, 1, value, 0, false}]] =
               eval.([List.last(fleet.arcs)], Source.pack([0, 0, 1, 0]))

      assert [[{2, 1, 1, ^value, 0, false}]] = eval.(fleet.arcs, fleet.members)

      for bad <- [-1, 0.5, 2] do
        assert_raise ArgumentError, fn -> eval.(fleet.arcs, Source.pack([bad, 0, 1, 0])) end
      end

      invalid = %{shell | "planes" => [a, Map.put(b, "altitude_km", 600)]}

      assert_raise ArgumentError, ~r/single altitude/, fn ->
        Sizing.run!([named(invalid)], opts)
      end
    end

    test "single-beam zenith spot averages reproduce the six published levels" do
      for {h, lux} <- [
            {500, 9.3},
            {561, 7.4},
            {888.3, 3.0},
            {1257.1, 1.5},
            {1676.5, 0.83},
            {2000, 0.58}
          ] do
        chi = 0.1283 + 0.7559 * :math.exp(-0.3878)
        r = 6378.137
        f = :math.tan(0.533 * :math.pi() / 360)

        site =
          Source.pack([
            1,
            0,
            0,
            r,
            0,
            0,
            r,
            f,
            1361,
            1,
            0.9,
            chi,
            45,
            0.2665,
            0,
            89.9,
            0,
            0.95 * h * f,
            0.1
          ])

        arc = Source.pack([r + h, 0, 0, 0, 0, 0, r + h, 0, 0, 0, 0, 0])
        frame = Source.pack([0, 0, 1, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1])

        [[{_, _, 1, value, 0, _}]] =
          KernelV8.sizing([arc], Source.pack([0, 0, 1, 0]), frame, site, [54.0])

        assert_in_delta value * 98, lux, if(lux < 1, do: 0.01, else: 0.06)
      end
    end

    test "Walker visibility and scaled disk means agree with brute-force planner states" do
      shell = %{
        "id" => "walk",
        "type" => "walker_delta",
        "inclination_deg" => 53,
        "raan_deg" => 191,
        "phase_deg" => 0,
        "altitude_km" => 561,
        "planes" => 3,
        "total" => 96,
        "phasing" => 1
      }

      {m, _} = ConstellationScaling.fleet_inputs!(%{"shells" => [shell]}, 96, 1)

      q =
        hd(m["requests"])
        |> put_in(~w(target latitude_deg), 0)
        |> put_in(~w(target longitude_deg), 89)
        |> put_in(~w(parameters maximum_target_sun_elevation_deg), 0)
        |> put_in(~w(parameters site_service region radius_km), 3.0)

      p = ReferenceMission.prepare!(%{m | "requests" => [q]})
      [request] = p.requests
      states = Enum.map(p.assets, &hd(&1.trajectory.states))

      {:ok, <<_::binary-size(24), sun::binary-size(24), _::float, rotation::binary>>} =
        Illumination.Indexed.pack_state(hd(states), p.context)

      frame = <<0.0::float, sun::binary, rotation::binary>>

      arc =
        Enum.map_join(states ++ [hd(states)], fn state ->
          Source.pack(Tuple.to_list(state.position_km) ++ [0, 0, 0])
        end)

      members = for i <- 0..95, into: <<>>, do: Source.pack([0, 10 * i, 1, 0])
      payload = hd(p.assets).capabilities[Illumination]
      {:ok, session, _} = Illumination.prepare(request, payload, p.context)

      <<geometry::binary-size(120), dark::float, inc::float, _::float, _::float, radius::float>> =
        Illumination.Indexed.pack_site(%{session | area: 1})

      site = <<geometry::binary, inc::float, dark::float, radius::float, 0.0001::float>>
      sizes = [20.0, 54.0, 100.0, 500.0]
      [results] = KernelV8.sizing([arc], members, frame, site, sizes)
      assert elem(hd(results), 2) > 0
      assert elem(List.last(results), 4) > 0

      for {side, {prefix, k, eligible, sum, _, _}} <- Enum.zip(sizes, results) do
        session = %{session | backend: :elixir, dimension: side, area: side * side}

        values =
          for state <- states do
            {:ok, row} = Illumination.evaluate_raw(state, nil, session)

            if Enum.all?(
                 row.checks,
                 &(&1["passed"] or &1["id"] in ~w(tracking_rate_known maximum_tracking_rate_deg_s))
               ) do
              {:ok, [{value, _}]} = Illumination.contributions([state], session)
              value
            else
              0.0
            end
          end

        assert eligible == Enum.count(values, &(&1 > 0))
        assert_in_delta sum, Enum.sum(values), max(sum * 1.0e-12, 1.0e-18)
        threshold = fn xs -> Enum.find_index(Enum.scan(xs, &+/2), &(&1 >= 0.0001)) end
        assert threshold.(values) == if(prefix == 0, do: nil, else: prefix - 1)
        assert threshold.(Enum.sort(values, :desc)) == if(k == 0, do: nil, else: k - 1)
      end
    end
  end
end
