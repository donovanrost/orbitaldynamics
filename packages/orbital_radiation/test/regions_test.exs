defmodule Orbital.Radiation.RegionsTest do
  # Call-count tracing observes the whole VM during this test.
  use ExUnit.Case, async: false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters, Series, Timeline}
  alias Orbital.Events.{EventDetectors.Thresholds, EventSearch}
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Radiation.{Orbit, Regions, Synthetic}

  defp series(opts) do
    bytes =
      File.read!(Application.app_dir(:orbital_astro, "priv/reference_data/finals2000A.daily"))

    {:ok, s} = Series.parse(bytes, opts)
    s
  end

  defp quantity(policy),
    do: Regions.quantity(Synthetic.prepare(), :b_nt, earth_orientation: policy)

  defp builds(fun) do
    Code.ensure_loaded!(CIPTable)
    session = :trace.session_create(:orientation_builds, self(), [])
    mfa = {CIPTable, :build, 3}

    try do
      1 = :trace.function(session, mfa, true, [:call_count])
      result = fun.()
      {result, elem(:trace.info(session, mfa, :call_count), 1)}
    after
      :trace.session_destroy(session)
    end
  end

  test "scan, roots and peaks share anchored knots and preserve all observations" do
    {:ok, fixed} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    daily = series([])
    offset = (daily.first_mjd + 2 - 51544.5) * 86400
    orbit = Orbit.source(:leo, 1, Frame.gcrf())

    source = Orbit.starting_at(%{orbit | stop: Epoch.new!(7200, :tai)}, offset)
    opts = Orbit.controls(source, 60)

    for policy <- [:nominal, fixed, daily, series(subdaily: [])] do
      {:ok, timeline} = Timeline.prepare(policy, source.start, source.stop)
      q = quantity(policy)
      assert {{:ok, result}, 1} = builds(fn -> Regions.crossings(source, q, 25_000, opts) end)
      assert result.windows != []

      for w <- result.windows,
          do: assert(w.peak.epoch_s >= w.starts_at_s and w.peak.epoch_s <= w.ends_at_s)

      report = fn child ->
        threshold = Thresholds.environment("high", child, 25_000, [])

        {:ok, report} =
          EventSearch.run(
            source,
            [threshold],
            Keyword.put(opts, :record_function_observations, ["high"])
          )

        report
      end

      observed = report.(q)
      assert observed["function_evaluation_count"] > observed["scan_epoch_count"]

      for other <- [quantity(timeline), %{q | prepare: nil}] do
        assert Regions.crossings(source, other, 25_000, opts) === {:ok, result}
        assert report.(other) === observed
      end
    end
  end

  test "full and interior grids retain split UTC epochs at trajectory anchors" do
    orbit = Orbit.source(:leo, 1, Frame.gcrf())

    states =
      for k <- 0..20 do
        {:ok, state} = orbit.sampler.(k * 60)
        %{state | epoch: Epoch.new!(760_000_000 + k * 60, 123_456_789_012_345, :utc)}
      end

    source =
      EventSearch.Source.from_trajectory!(
        %Orbital.Foundation.Trajectory{scenario_id: "split", states: states, assumptions: %{}},
        interpolation: :cubic_hermite
      )

    q = quantity(:nominal)
    opts = Orbit.controls(source, 60)
    t = Epoch.to_seconds(source.start)
    candidates = Keyword.put(opts, :candidate_intervals, [{t + 310, t + 890}])

    for {controls, first, last} <- [{opts, 0, 20}, {candidates, 5, 15}] do
      assert {:ok, _, window} = EventSearch.prepare(source, [q], controls)
      assert window.starts_at == Enum.at(states, first).epoch
      assert window.ends_at == Enum.at(states, last).epoch
      assert {{:ok, result}, 1} = builds(fn -> Regions.crossings(source, q, 25_000, controls) end)
      assert Regions.crossings(source, %{q | prepare: nil}, 25_000, controls) === {:ok, result}
    end
  end

  test "sparse spans use bounded batches, while a dense candidate run uses one table" do
    source = Orbit.source(:leo, 65, Frame.earth_inertial_j2000())
    q = quantity(:nominal)

    assert {{:ok, _}, count} =
             builds(fn -> Regions.crossings(source, q, 1.0e9, Orbit.controls(source, 86400)) end)

    assert count > 1
    opts = Keyword.put(Orbit.controls(source, 10), :candidate_intervals, [{100, 1000}])
    assert {{:ok, _}, 1} = builds(fn -> Regions.crossings(source, q, 1.0e9, opts) end)
    assert {:ok, [prepared], window} = EventSearch.prepare(source, [q], opts)
    assert Epoch.to_seconds(window.starts_at) == 90
    assert Epoch.to_seconds(window.ends_at) == 1010
    {:ok, outside} = source.sampler.(1020)
    assert_raise ArgumentError, ~r/outside_cip_table/, fn -> prepared.evaluate.(outside) end
  end

  test "unsupported daily coverage fails preparation only for celestial frames" do
    q = quantity(series([]))
    source = Orbit.source(:leo, 1, Frame.gcrf())
    opts = Orbit.controls(source, 60)

    assert {:error, {:event_function_preparation_failed, "radiation.b_nt", _}} =
             Regions.crossings(source, q, 1, opts)

    assert {{:ok, _}, 0} = builds(fn -> Regions.crossings(Orbit.source(:leo), q, 1.0e9, opts) end)
  end
end
