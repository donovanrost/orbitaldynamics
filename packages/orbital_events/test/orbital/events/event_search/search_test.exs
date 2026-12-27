defmodule Orbital.Events.EventSearch.SearchTest do
  use ExUnit.Case, async: true

  alias Orbital.{
    Foundation.Epoch,
    Foundation.Frame,
    Foundation.StateVector,
    Foundation.Trajectory,
    Events.EventDetector,
    Events.EventSearch
  }

  alias Orbital.Events.EventSearch.{Source, Function}
  alias Orbital.Events.EventDetectors.{Nodes, Apsides, Thresholds}
  defp frame, do: Frame.new!(:toy, :toy, :inertial)
  defp state(t), do: StateVector.new!({t, 1, 0}, {1, 0, 0}, Epoch.new!(t, :tai), frame())

  defp source(callback \\ fn t -> {:ok, state(t)} end, a \\ 0, b \\ 10),
    do:
      Source.new!(callback, Epoch.new!(a, :tai), Epoch.new!(b, :tai), frame(), %{
        "evaluation" => "analytic_test_state"
      })

  defp function(id, fun, opts \\ []),
    do: Function.new!(id, fun, [units: "test", value_tolerance: 1.0e-10] ++ opts)

  defp controls(opts \\ []),
    do:
      Keyword.merge(
        [
          starts_at: Epoch.new!(0, :tai),
          ends_at: Epoch.new!(10, :tai),
          max_check_step_s: 3,
          time_tolerance_s: 1.0e-7,
          max_iterations: 64,
          max_evaluations: 10000,
          include_samples: true
        ],
        opts
      )

  defp search(f, opts \\ [], s \\ source()), do: EventSearch.run(s, List.wrap(f), controls(opts))
  defp result(report), do: hd(report["results"])

  test "preparation follows searched cells, clips coverage and propagates through composites" do
    q = function("q", fn _ -> raise "unprepared" end)

    ready = %{
      q
      | evaluate: fn _ -> {:ok, 2, nil, %{}} end,
        scan_batch: fn _ -> raise "disabled" end
    }

    q = %{
      q
      | prepare: fn window ->
          send(self(), {:prepared, window})
          {:ok, ready}
        end
    }

    threshold = Thresholds.environment("high", q, 1, [])

    combined =
      Function.combine("both", [{threshold, 1}, {threshold, 2}], :all, value_tolerance: 0)

    opts = controls(candidate_intervals: [{4, 5}])
    assert {:ok, [prepared], window} = EventSearch.prepare(source(), [combined], opts)

    assert window == %{
             starts_at: Epoch.new!(3, :tai),
             ends_at: Epoch.new!(6, :tai),
             frame: frame(),
             samples: 2
           }

    assert_receive {:prepared, ^window}
    assert_receive {:prepared, ^window}
    assert prepared.prepare == nil
    assert {:ok, 0.5, nil, %{}} = Function.call(prepared, state(4))
    assert {:ok, [single], _} = EventSearch.prepare(source(), [q], opts)
    assert single.scan_batch == nil
    assert_receive {:prepared, ^window}
    assert {:ok, _, nil} = EventSearch.prepare(source(), [q], controls(candidate_intervals: []))
    refute_received {:prepared, _}

    extrema =
      Orbital.Events.EventDetectors.Extrema.function("rate", source(), q, 4, value_tolerance: 0)

    assert {:ok, _, _} = EventSearch.prepare(source(), [extrema], opts)
    assert_received {:prepared, %{starts_at: a, ends_at: b}}
    assert {a, b} == {source().start, source().stop}

    assert {:ok, _, clipped} =
             EventSearch.prepare(source(), [q], controls(starts_at: Epoch.new!(-1, :tai)))

    assert clipped.starts_at == source().start
  end

  test "sample checks call the prepared prerequisite and preparation shares run validation" do
    q = function("q", fn _ -> raise "unprepared" end)
    ready = %{q | evaluate: fn _ -> {:ok, 2, nil, %{"ready" => true}} end}
    q = %{q | prepare: fn _ -> {:ok, ready} end}
    other = function("other", fn _ -> {:ok, 1, nil, %{}} end)
    check = fn _, %{"ready" => true}, 1 -> :ok end
    assert {:ok, _} = search([other, q], sample_check: {"q", check})
    assert {:error, _} = error = EventSearch.prepare(source(), [q], [])
    assert EventSearch.run(source(), [q], []) == error
  end

  test "single ground-function cache preserves scalar samples, brackets, audits and budgets" do
    s =
      Source.from_trajectory!(
        %Trajectory{scenario_id: "ground", states: [state(0), state(10)], assumptions: %{}},
        interpolation: :cubic_hermite
      )

    for {left, right} <- [{1.25, 8.45}, {3.0, 6.0}, {1.2, 1.8}, {-1, 11}, {11, 12}],
        budget <- [5, 10000] do
      f =
        function(
          "elevation",
          fn state ->
            t = Epoch.to_seconds(state.epoch)
            value = (t - left) * (right - t)
            {:ok, value, nil, %{"elevation_deg" => value}}
          end,
          condition: :nonnegative
        )

      opts = controls(max_evaluations: budget)
      assert EventSearch.ground_search(s, f, opts) == EventSearch.run(s, [f], opts)
    end
  end

  test "physical ground search matches the general report and every one-second pass over six hours" do
    alias Orbital.Astro.{
      Scenario,
      Propagators.J2Drag,
      EarthOrientation.Series,
      EarthOrientation.Timeline
    }

    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, SurfaceSite}
    alias Orbital.Events.Events.Products

    spacecraft =
      Spacecraft.new!("sat_a", 100.0,
        propellant_mass_kg: 5.0,
        area_m2: 2.0,
        drag_coefficient: 2.2
      )

    t = 845_510_400.0

    initial =
      StateVector.new!(
        {7000.0, 0.0, 0.0},
        {0.0, 4.5, 6.0},
        Epoch.new!(t),
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!("scenario_a", spacecraft, initial,
        duration_s: 21600.0,
        output_step_s: 10.0,
        central_body: CentralBody.earth()
      )

    {:ok, trajectory} = J2Drag.propagate(scenario, max_step_s: 10.0)

    {:ok, series} =
      Series.parse(
        File.read!(Application.app_dir(:orbital_astro, "priv/reference_data/finals2000A.daily")),
        column_set: :bulletin_b
      )

    {:ok, timeline} = Timeline.for_states(series, trajectory.states)

    # The first pass peaks just 0.04 degrees above the mask.
    station = SurfaceSite.new!("station", 45, 160, minimum_elevation_deg: 4.45)
    opts = [ground_station: station, earth_orientation: timeline, root_tolerance_s: 1.0e-6]
    source = Source.from_trajectory!(trajectory, interpolation: :cubic_hermite)
    f = Products.ground_function(:ground_station_access, station, CentralBody.earth(), timeline)
    controls = Products.controls(source, trajectory, opts)
    assert {:ok, report} = EventSearch.ground_search(source, f, controls)
    assert {:ok, ^report} = EventSearch.run(source, [f], controls)
    assert length(result(report)["scan_samples"]) == 2161

    assert {:ok, [first | _] = windows} = Products.access(trajectory, opts)
    assert length(windows) == 4
    assert first.metadata.max_elevation_deg < 4.5
    assert Epoch.to_seconds(first.ends_at) - Epoch.to_seconds(first.starts_at) < 40

    # Split at epochs outside passes to stay below the per-search interval limit.
    dense =
      for offset <- [0, 7200, 14400], reduce: [] do
        acc ->
          span =
            Keyword.merge(controls,
              starts_at: Epoch.new!(t + offset),
              ends_at: Epoch.new!(t + offset + 7200),
              max_check_step_s: 1.0,
              include_samples: false
            )

          assert {:ok, scan} = EventSearch.run(source, [f], span)
          assert scan["status"] == "complete_under_search_policy"
          acc ++ result(scan)["condition_windows"]
      end

    assert length(dense) == length(windows)

    for {w, d} <- Enum.zip(windows, dense) do
      assert_in_delta Epoch.to_seconds(w.starts_at), d["starts_at_s"], 1.0e-6
      assert_in_delta Epoch.to_seconds(w.ends_at), d["ends_at_s"], 1.0e-6
    end
  end

  test "accelerated point reports preserve shared midpoint counts and recheck every root" do
    functions = [
      function("rise", fn s ->
        {:ok, Epoch.to_seconds(s.epoch) - 1.25, nil, %{"side" => "up"}}
      end),
      %{
        function("fall", fn s -> {:ok, 1.75 - Epoch.to_seconds(s.epoch), nil, %{}} end)
        | value_tolerance: 0.001
      }
    ]

    opts = controls(max_check_step_s: 5, time_tolerance_s: 1.25, include_samples: false)
    # Both searches visit 2.5 and 1.25. Only the falling function also
    # evaluates the last midpoint at 1.875 before the width check.
    scan = fn [a, b, _], 0.001 ->
      half = a + (b - a) / 2
      quarter = a + (half - a) / 2
      mid = quarter + (half - quarter) / 2

      {6, 11,
       [[{quarter, quarter, quarter, true, 0.0}], [{quarter, half, mid, false, 1.75 - mid}]]}
    end

    assert {:ok, report} = EventSearch.run(source(), functions, opts)
    assert EventSearch.point_search(source(), functions, opts, scan) === {:ok, report}

    wrong = fn times, tol ->
      {q, e, [first, [root]]} = scan.(times, tol)
      {q, e, [first, [put_elem(root, 4, 0.0)]]}
    end

    assert :fallback = EventSearch.point_search(source(), functions, opts, wrong)
  end

  test "point accelerator declines unsupported searches before dispatch" do
    scan = fn _, _ -> flunk("unsupported scan was dispatched") end
    f = function("margin", fn _ -> {:ok, 1, nil, %{}} end)
    opts = controls(include_samples: false)

    for changed <- [
          %{f | condition: :nonnegative},
          %{f | direction: :increasing},
          %{f | root_filter: fn _ -> true end}
        ] do
      assert :fallback = EventSearch.point_search(source(), [changed], opts, scan)
    end

    for jump <- [5.0, 10.0] do
      src = %{source() | provenance: %{"discontinuities_s" => [jump]}}
      assert :fallback = EventSearch.point_search(src, [f], opts, scan)
      assert {:error, :discontinuous_state_source} = EventSearch.run(src, [f], opts)
    end

    assert :fallback = EventSearch.point_search(source(), [f], controls(), scan)
  end

  test "exact hits use immediate neighbours within each run and suppress near-zero plateaus" do
    f =
      function("zeros", fn state ->
        case Epoch.to_seconds(state.epoch) do
          t when t == 1 -> {:unknown, :gap}
          t when t == 3 -> {:ok, -1, nil, %{}}
          t when t == 7 -> {:ok, 1.0e-12, nil, %{}}
          t when t == 9 -> {:ok, 1, nil, %{}}
          t when t == 10 -> {:ok, 0, -1, %{}}
          _ -> {:ok, 0, nil, %{}}
        end
      end)

    assert {:ok, report} =
             search(f, max_check_step_s: 1, candidate_intervals: [{0, 3.9}, {6.1, 10}])

    assert report["status"] == "unknown"

    assert Enum.map(result(report)["events"], &{&1["epoch_s"], &1["direction"]}) ==
             [{0.0, "boundary"}, {2.0, "boundary"}, {4.0, "boundary"}, {10.0, "decreasing"}]
  end

  test "a sign change across an impulse cannot be refined as a continuous root" do
    f =
      function("jump", fn state ->
        {:ok, if(Epoch.to_seconds(state.epoch) < 5, do: -1, else: 1), nil, %{}}
      end)

    assert {:error, :discontinuous_state_source} =
             search(f, [], %{source() | provenance: %{"discontinuities_s" => [5.0]}})
  end

  test "candidate spans retain original grid cells and never bridge a proved gap" do
    f = function("always", fn _ -> {:ok, 1, nil, %{}} end, condition: :nonnegative)
    opts = [max_check_step_s: 2, candidate_intervals: [{0.5, 1.5}, {8.1, 9.9}]]
    assert {:ok, report} = search(f, opts)
    assert report["scan_epoch_count"] == 4

    assert Enum.map(report["searched_scan_intervals"], &{&1["starts_at_s"], &1["ends_at_s"]}) ==
             [{0.0, 2.0}, {8.0, 10.0}]

    assert Enum.map(result(report)["condition_windows"], &{&1["starts_at_s"], &1["ends_at_s"]}) ==
             [{0.0, 2.0}, {8.0, 10.0}]

    budget = report["function_evaluation_count"] + report["source_query_count"]

    assert {:error, :event_search_evaluation_budget_exhausted} =
             search(f, Keyword.put(opts, :max_evaluations, budget - 1))

    assert {:ok, empty} = search(f, candidate_intervals: [])
    assert empty["scan_epoch_count"] == 0
    assert result(empty)["condition_windows"] == []
  end

  test "certified interior cells preserve both crossing brackets and the gap between scan runs" do
    f =
      function(
        "margin",
        fn state ->
          t = Epoch.to_seconds(state.epoch)
          {:ok, (t - 0.83) * (9.13 - t), nil, %{}}
        end,
        condition: :nonnegative
      )

    opts = [max_check_step_s: 0.25, candidate_intervals: [{0, 4}, {6, 10}]]
    assert {:ok, reference} = search(f, opts)
    assert {:ok, fast} = search(f, Keyword.put(opts, :certified_interiors, [{1.1, 8.9}]))
    assert fast["searched_scan_intervals"] == reference["searched_scan_intervals"]
    assert result(fast)["events"] == result(reference)["events"]
    assert result(fast)["condition_windows"] == result(reference)["condition_windows"]
    assert fast["scan_epoch_count"] < reference["scan_epoch_count"]
    assert fast["certified_grid_gap_s"] > 0
  end

  test "sparse day grids charge retained cells, including exact touches and a short final cell" do
    f = function("always", fn _ -> {:ok, 1, nil, %{}} end, condition: :nonnegative)
    src = source(fn t -> {:ok, state(t)} end, 0, 86401)

    opts = [
      ends_at: Epoch.new!(86401, :tai),
      max_check_step_s: 2,
      candidate_intervals: [
        {-3, -1},
        {2, 2},
        {2.1, 3.1},
        {40001, 40001},
        {86401, 86401},
        {86405, 86406}
      ]
    ]

    assert {:ok, r} = search(f, opts, src)

    assert Enum.map(r["searched_scan_intervals"], &{&1["starts_at_s"], &1["ends_at_s"]}) ==
             [{0, 4}, {40000, 40002}, {86400, 86401}]

    assert r["scan_epoch_count"] == 7

    assert {:error, {:invalid_event_search, "event scan exceeds 10000 intervals"}} =
             search(f, Keyword.put(opts, :candidate_intervals, [{0, 86401}]), src)
  end

  test "checked samples match wrapped margins across nested calls, late source gaps and the budget boundary" do
    s = source(fn t -> if t == 7.25, do: {:unknown, :late_gap}, else: {:ok, state(t)} end)

    prerequisite =
      function("baseline", fn state ->
        if Epoch.to_seconds(state.epoch) == 3,
          do: {:unknown, :no_baseline},
          else: {:ok, 1, nil, %{ready: true, epoch: Epoch.to_seconds(state.epoch)}}
      end)

    margin =
      function(
        "margin",
        fn state ->
          t = Epoch.to_seconds(state.epoch)
          {:ok, if(t == 1.25, do: -1, else: 8.3 - t), nil, %{units: "s"}}
        end,
        condition: :nonnegative
      )

    nested =
      function("nested", fn _ ->
        {:ok, -1, _, _} = Function.call(margin, state(1.25))
        {:unknown, :late_gap} = Source.at(s, 7.25)
        {:ok, 1, nil, %{}}
      end)

    verify = fn _, %{"ready" => true}, value when is_number(value) -> :ok end

    wrap = fn child ->
      %{
        child
        | evaluate: fn state ->
            with {:ok, _, _, evidence} <- Function.call(prerequisite, state),
                 {:ok, value, _, _} = result <- Function.call(child, state) do
              :ok = verify.(child, evidence, value)
              result
            end
          end
      }
    end

    opts = [record_function_observations: [prerequisite.id]]
    guarded = Keyword.put(opts, :sample_check, {prerequisite.id, verify})
    old = [prerequisite, wrap.(margin), wrap.(nested)]
    new = [prerequisite, margin, nested]

    project = fn %{"epoch" => t} ->
      {:ok, if(t == 1.25, do: -1, else: 8.3 - t), nil, %{units: "s"}}
    end

    projected = [
      prerequisite,
      %{margin | observation_projection: {prerequisite.id, prerequisite.evaluate, project}},
      nested
    ]

    wrong_source = [
      prerequisite,
      %{
        margin
        | observation_projection:
            {prerequisite.id, margin.evaluate, fn _ -> flunk("mismatched prerequisite") end}
      },
      nested
    ]

    assert {:ok, expected} = search(old, opts, s)
    assert {:ok, ^expected} = search(new, guarded, s)

    assert {:ok, ^expected} = search(projected, guarded, s)
    assert {:ok, ^expected} = search(wrong_source, guarded, s)

    budget = expected["source_query_count"] + expected["function_evaluation_count"]
    assert {:ok, expected_at_limit} = search(old, Keyword.put(opts, :max_evaluations, budget), s)

    assert {:ok, ^expected_at_limit} =
             search(new, Keyword.put(guarded, :max_evaluations, budget), s)

    for {fs, options} <- [{old, opts}, {new, guarded}, {projected, guarded}] do
      assert {:error, :event_search_evaluation_budget_exhausted} =
               search(fs, Keyword.put(options, :max_evaluations, budget - 1), s)
    end
  end

  test "refines directed crossings and estimated windows with explicit timing brackets" do
    f =
      function("cross", fn s -> {:ok, Epoch.to_seconds(s.epoch) - 4.3, 1, %{}} end,
        condition: :nonnegative
      )

    assert {:ok, report} = search(f)
    assert report["status"] == "complete_under_search_policy"
    [event] = result(report)["events"]
    assert event["direction"] == "increasing"
    assert event["bracket_start_s"] <= 4.3 and event["bracket_end_s"] >= 4.3
    assert event["bracket_width_s"] <= 1.0e-7
    assert event["timing_target"] == "event_function_zero"
    [window] = result(report)["condition_windows"]
    assert_in_delta window["starts_at_s"], 4.3, 1.0e-7
    assert window["ends_at_s"] == 10
    assert window["start_boundary"]["kind"] == "estimated_event"
    assert window["end_boundary"]["kind"] == "scan_or_search_clip"
    assert :json.encode(report) |> IO.iodata_length() > 0
  end

  test "observed derivative extremum discovers two roots hidden within a scan interval" do
    f =
      function(
        "island",
        fn s ->
          t = Epoch.to_seconds(s.epoch)
          {:ok, (t - 5) * (t - 5) - 1, 2 * (t - 5), %{}}
        end,
        condition: :nonpositive
      )

    assert {:ok, r} = search(f, max_check_step_s: 10)

    assert Enum.map(result(r)["events"], & &1["epoch_s"])
           |> Enum.zip([4, 6])
           |> Enum.all?(fn {a, b} -> abs(a - b) < 1.0e-7 end)

    [window] = result(r)["condition_windows"]
    assert_in_delta window["starts_at_s"], 4, 1.0e-7
    assert_in_delta window["ends_at_s"], 6, 1.0e-7
  end

  test "grazing tolerance contacts identify a stationary point without claiming a scalar zero" do
    f =
      function("graze", fn s ->
        t = Epoch.to_seconds(s.epoch)
        {:ok, (t - 4.3) * (t - 4.3), 2 * (t - 4.3), %{}}
      end)

    assert {:ok, r} = search(f, max_check_step_s: 10)
    [event] = result(r)["events"]
    assert event["direction"] == "touching"
    assert_in_delta event["epoch_s"], 4.3, 1.0e-7
    assert event["timing_target"] == "stationary_point_not_proven_function_zero"
    assert event["value"] <= 1.0e-10

    near =
      function("near", fn s ->
        t = Epoch.to_seconds(s.epoch)
        {:ok, (t - 4.3) * (t - 4.3) + 1.0e-11, 2 * (t - 4.3), %{}}
      end)

    assert {:ok, r} = search(near, max_check_step_s: 10)
    assert hd(result(r)["events"])["value"] > 0
    assert hd(result(r)["events"])["event_class"] == "stationary_contact_within_value_tolerance"
  end

  test "grazes without derivative evidence are explicitly outside the discovery guarantee" do
    f =
      function("no_rate", fn s ->
        t = Epoch.to_seconds(s.epoch)
        {:ok, (t - 4.3) * (t - 4.3), nil, %{}}
      end)

    assert {:ok, r} = search(f, max_check_step_s: 10)
    assert result(r)["events"] == []
    assert Enum.any?(r["limits"], &String.contains?(&1, "no proof"))
  end

  test "flat and near-flat zero paths do not fabricate isolated events" do
    for value <- [0, 1.0e-12] do
      f = function("flat", fn _ -> {:ok, value, 0, %{}} end)
      assert {:ok, r} = search(f)
      assert r["status"] == "unknown"
      assert result(r)["events"] == []

      assert Enum.all?(
               result(r)["uncovered_intervals"],
               &(&1["reason"] == "nonisolated_or_underresolved_zero")
             )
    end
  end

  test "unknown scan or refinement samples are never bridged; providers and budgets fail closed" do
    f = function("cross", fn s -> {:ok, Epoch.to_seconds(s.epoch) - 5.3, 1, %{}} end)

    hole =
      source(fn t ->
        if t > 4 and t < 6, do: {:unknown, :missing_state}, else: {:ok, state(t)}
      end)

    assert {:ok, r} = search(f, [], hole)
    assert r["status"] == "unknown"
    assert result(r)["events"] == []
    assert result(r)["uncovered_intervals"] != []
    assert {:error, :source_down} = search(f, [], source(fn _ -> {:error, :source_down} end))
    assert {:error, :event_search_evaluation_budget_exhausted} = search(f, max_evaluations: 1)
    assert {:ok, r} = search(f, max_iterations: 1)
    assert r["status"] == "unknown"
    assert result(r)["events"] == []
  end

  test "bounded source coverage leaves gaps while retaining observed interior events" do
    f = function("cross", fn s -> {:ok, Epoch.to_seconds(s.epoch) - 5, 1, %{}} end)

    assert {:ok, r} =
             search(f, [starts_at: Epoch.new!(-3, :tai), ends_at: Epoch.new!(13, :tai)], source())

    assert r["status"] == "unknown"
    assert length(result(r)["events"]) == 1
    assert Enum.any?(result(r)["uncovered_intervals"], &(&1["starts_at_s"] < 0))
    assert Enum.any?(result(r)["uncovered_intervals"], &(&1["ends_at_s"] > 10))
  end

  test "exact sample roots deduplicate, direction filters apply and boundary ambiguity is explicit" do
    f = function("root", fn s -> {:ok, Epoch.to_seconds(s.epoch) - 3, 1, %{}} end)
    assert {:ok, r} = search(f)
    assert length(result(r)["events"]) == 1
    f = %{f | direction: :decreasing}
    assert {:ok, r} = search(f)
    assert result(r)["events"] == []

    f =
      function("boundary", fn s -> {:ok, Epoch.to_seconds(s.epoch), nil, %{}} end,
        direction: :increasing
      )

    assert {:ok, r} = search(f)
    assert r["status"] == "unknown"
  end

  test "source/frame/time validation is strict and shared state queries are cached across functions" do
    sampler = fn t ->
      send(self(), {:queried, t * 1.0})
      {:ok, state(t)}
    end

    make = fn id -> function(id, fn s -> {:ok, Epoch.to_seconds(s.epoch) - 4.3, 1, %{}} end) end
    assert {:ok, r} = search([make.("a"), make.("b")], [], source(sampler))
    times = drain([])
    assert length(times) == length(Enum.uniq(times))
    assert length(times) == r["source_query_count"]
    assert r["function_evaluation_count"] > r["source_query_count"]
    wrong = source(fn t -> {:ok, %{state(t) | frame: Frame.earth_inertial_j2000()}} end)
    assert {:error, {:invalid_event_search, _}} = search(make.("a"), [], wrong)

    assert {:error, {:invalid_event_search, _}} =
             search(make.("a"), starts_at: Epoch.new!(0, :utc))

    assert {:error, {:invalid_event_search, _}} = search([make.("a"), make.("a")])
  end

  defp drain(acc) do
    receive do
      {:queried, t} -> drain([t | acc])
    after
      0 -> acc
    end
  end

  test "explicit Hermite source preserves polynomial state/velocity and its timing scope" do
    poly = fn t ->
      StateVector.new!({t * t, 1, 0}, {2 * t, 0, 0}, Epoch.new!(t, :tai), frame())
    end

    trajectory = %Trajectory{scenario_id: "poly", states: [poly.(0), poly.(10)], assumptions: %{}}
    source = Source.from_trajectory!(trajectory, interpolation: :cubic_hermite)
    assert {:ok, state} = Source.at(source, 3.5)
    assert_in_delta elem(state.position_km, 0), 12.25, 1.0e-12
    assert_in_delta elem(state.velocity_km_s, 0), 7, 1.0e-12

    f =
      Thresholds.scalar(
        "x",
        fn s -> {:ok, elem(s.position_km, 0), elem(s.velocity_km_s, 0), %{}} end,
        25,
        units: "km",
        value_tolerance: 1.0e-9
      )

    assert {:ok, r} = search(f, [], source)
    assert_in_delta hd(result(r)["events"])["epoch_s"], 5, 1.0e-7
    assert r["source"]["provenance"]["evaluation"] == "cubic_hermite_sample_interpolant"
  end

  defp ellipse(t) do
    a = 2.0
    e = 0.25
    n = :math.sqrt(1 / (a * a * a))
    mean = n * t + 0.37

    anomaly =
      Enum.reduce(1..20, mean, fn _, x ->
        x - (x - e * :math.sin(x) - mean) / (1 - e * :math.cos(x))
      end)

    factor = :math.sqrt(1 - e * e)
    x = a * (:math.cos(anomaly) - e)
    y = a * factor * :math.sin(anomaly)
    vx = -a * n * :math.sin(anomaly) / (1 - e * :math.cos(anomaly))
    vy = a * n * factor * :math.cos(anomaly) / (1 - e * :math.cos(anomaly))
    inclination = :math.pi() / 6

    StateVector.new!(
      {x, y * :math.cos(inclination), y * :math.sin(inclination)},
      {vx, vy * :math.cos(inclination), vy * :math.sin(inclination)},
      Epoch.new!(t, :tai),
      frame()
    )
  end

  test "nodes and apsides match independently specified Kepler contact times" do
    n = :math.sqrt(1 / 8)
    period = 2 * :math.pi() / n
    src = source(fn t -> {:ok, ellipse(t)} end, 0, period * 1.1)

    functions = [
      Nodes.function("nodes", {0, 0, 1}, value_tolerance: 1.0e-10),
      Apsides.function("apsides", value_tolerance: 1.0e-10)
    ]

    assert {:ok, r} =
             EventDetector.search(
               src,
               functions,
               controls(ends_at: Epoch.new!(period * 1.1, :tai), max_check_step_s: 1)
             )

    for result <- r["results"] do
      assert length(result["events"]) == 2

      for {event, time} <-
            Enum.zip(result["events"], [(:math.pi() - 0.37) / n, (2 * :math.pi() - 0.37) / n]),
          do: assert_in_delta(event["epoch_s"], time, 1.0e-7)
    end

    assert Enum.map(Enum.at(r["results"], 0)["events"], & &1["type"]) == [
             "descending_node",
             "ascending_node"
           ]

    assert Enum.map(Enum.at(r["results"], 1)["events"], & &1["type"]) == ["apoapsis", "periapsis"]
  end

  test "detector behaviour adapters require explicit interpolation and retain model evidence" do
    states = Enum.map(0..20, &ellipse/1)
    trajectory = %Trajectory{scenario_id: "ellipse", states: states, assumptions: %{}}

    assert {:ok, events} =
             Nodes.detect(trajectory,
               normal: {0, 0, 1},
               value_tolerance: 1.0e-10,
               interpolation: :cubic_hermite,
               search: controls(ends_at: Epoch.new!(20, :tai), max_check_step_s: 1)
             )

    assert Enum.map(events, & &1.type) == [:descending_node, :ascending_node]

    assert hd(events).metadata["state_source"]["provenance"]["evaluation"] ==
             "cubic_hermite_sample_interpolant"

    assert {:ok, events} =
             Apsides.detect(trajectory,
               value_tolerance: 1.0e-10,
               interpolation: :cubic_hermite,
               search: controls(ends_at: Epoch.new!(20, :tai), max_check_step_s: 1)
             )

    assert Enum.map(events, & &1.type) == [:apoapsis, :periapsis]

    assert {:error, {:invalid_event_search, _}} =
             Nodes.detect(trajectory,
               normal: {0, 0, 1},
               value_tolerance: 1.0e-10,
               search: controls()
             )
  end

  test "window midpoint contradictions cannot fabricate a full interval or conceal an observed island" do
    for sign <- [-1, 1] do
      f =
        function(
          "island",
          fn s ->
            t = Epoch.to_seconds(s.epoch)
            {:ok, sign * ((t - 0.5) * (t - 0.5) - 0.1), nil, %{}}
          end,
          condition: :nonpositive
        )

      assert {:ok, r} = search(f, max_check_step_s: 1, ends_at: Epoch.new!(1, :tai))
      assert r["status"] == "unknown"
      assert result(r)["condition_windows"] == []

      assert hd(result(r)["uncovered_intervals"])["reason"] ==
               "unresolved_crossings_observed_by_window_midpoint"
    end
  end

  test "small endpoint residuals do not excuse observed failures outside root uncertainty bands" do
    f =
      function(
        "island",
        fn s ->
          t = Epoch.to_seconds(s.epoch)
          {:ok, (t - 1.0e-12) * (t - 0.48) * (t - 0.9), nil, %{}}
        end,
        condition: :nonnegative
      )

    assert {:ok, r} = search(f, max_check_step_s: 1, ends_at: Epoch.new!(1, :tai))
    assert r["status"] == "unknown"

    refute Enum.any?(
             result(r)["condition_windows"],
             &(&1["starts_at_s"] == 0 and &1["ends_at_s"] == 1)
           )

    assert result(r)["uncovered_intervals"] != []
  end

  test "invalid nested rates and ignored nested provider errors fail closed and restore context" do
    bad = function("bad", fn _ -> {:ok, 1, :invalid_rate, %{}} end, condition: :nonnegative)
    composite = Function.combine("parent", [{bad, 1}], :all, value_tolerance: 1.0e-10)
    assert {:error, {:invalid_event_search, _}} = search(composite)
    down = source(fn _ -> {:error, :nested_provider_down} end)

    outer =
      function("outer", fn state ->
        Source.at(down, Epoch.to_seconds(state.epoch))
        {:ok, 1, 0, %{}}
      end)

    assert {:error, :nested_provider_down} = search(outer)
    assert {:error, :nested_provider_down} = Source.at(down, 0)
    assert {:ok, _} = search(function("valid", fn _ -> {:ok, 1, 0, %{}} end))
  end

  test "circular apsides and equatorial nodes have no invented isolated event times" do
    circle =
      source(fn t ->
        {:ok,
         StateVector.new!(
           {:math.cos(t), :math.sin(t), 0},
           {-:math.sin(t), :math.cos(t), 0},
           Epoch.new!(t, :tai),
           frame()
         )}
      end)

    assert {:ok, r} =
             search(
               [
                 Apsides.function("apsides", value_tolerance: 1.0e-10),
                 Nodes.function("nodes", {0, 0, 1}, value_tolerance: 1.0e-10)
               ],
               [],
               circle
             )

    assert r["status"] == "unknown"
    assert Enum.all?(r["results"], &(&1["events"] == []))
  end

  test "scan samples retain normalized callback metadata and reject invalid metadata" do
    f = function("metadata", fn _ -> {:ok, 1, nil, %{values: [:ok, nil]}} end)
    assert {:ok, report} = search(f)

    assert Enum.all?(
             result(report)["scan_samples"],
             &(&1["metadata"] == %{"values" => ["ok", :null]})
           )

    bad = %{f | evaluate: fn _ -> {:ok, 1, nil, %{values: [self()]}} end}
    assert {:error, {:invalid_event_search, reason}} = search(bad)
    assert reason =~ "event metadata"
  end

  test "optional function observations retain nested refinement evidence without extra work or changing ordinary reports" do
    model =
      function("model", fn s -> {:ok, 1, nil, %{"epoch" => Epoch.to_seconds(s.epoch)}} end)

    crossing =
      function("constraint", fn s ->
        {:ok, _, _, m} = Function.call(model, s)
        {:ok, m["epoch"] - 4.3, nil, %{}}
      end)

    fs = [model, crossing]
    assert {:ok, ordinary} = EventSearch.run(source(), fs, controls())

    assert {:ok, recorded} =
             EventSearch.run(source(), fs, controls(record_function_observations: ["model"]))

    assert Map.drop(recorded, ["recorded_function_ids", "function_observations"]) == ordinary

    assert Enum.any?(
             recorded["function_observations"],
             &(&1["epoch_s"] == 4.5 and &1["metadata"]["epoch"] == 4.5)
           )

    assert {:error, {:invalid_event_search, _}} =
             EventSearch.run(source(), fs, controls(record_function_observations: ["missing"]))

    assert Orbital.Events.EventSearch.Context.current() == nil
  end
end
