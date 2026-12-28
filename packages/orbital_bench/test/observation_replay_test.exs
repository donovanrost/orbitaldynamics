defmodule Orbital.Bench.ObservationReplayTest do
  use ExUnit.Case, async: false
  alias Orbital.Bench.{AttitudeBaseline, ObservationPlan, ObservationReplay}
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  alias ObservationReplay, as: Replay

  @second 1_000_000_000
  @degrees 180 / :math.pi()
  @fixture "native/observation/fixtures"

  setup_all do
    Replay.build!()

    dir =
      Path.join(System.tmp_dir!(), "wheel-#{System.unique_integer([:positive])}-#{System.pid()}")

    File.mkdir!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    Replay.record!(dir)
    {:ok, dir: dir}
  end

  test "the offline GPS plan and recorded inputs agree" do
    moving = ObservationPlan.moving_bytes()

    if System.get_env("UPDATE_NADIR") == "1",
      do: File.write!(Replay.fixture("nadir_plan"), moving)

    assert moving == Replay.read("nadir_plan")
    candidate = ObservationPlan.candidate_bytes()

    if System.get_env("UPDATE_CANDIDATE") == "1",
      do: File.write!(Replay.fixture("candidate_plan"), candidate)

    assert candidate == Replay.read("candidate_plan")
    plan = ObservationPlan.bytes()

    if System.get_env("UPDATE_OBSERVATION_PLAN") == "1",
      do: File.write!(Path.join(@fixture, "plan.bin"), plan)

    assert plan == Replay.read("plan")
    <<gps::binary-size(8), frames::binary>> = plan

    <<_::binary-size(17), ^gps::binary-size(8), _::binary-size(568), ^frames::binary-size(2064),
      _::binary>> = Replay.read("input")
  end

  defp floats(bytes), do: for(<<x::little-float-64 <- bytes>>, do: x)

  defp distance(a, b),
    do: :math.sqrt(Enum.zip_reduce(a, b, 0.0, fn x, y, sum -> sum + (x - y) * (x - y) end))

  defp check_shadow(second, name, bytes, plant) do
    row = ObservationPlan.row(second)

    {coverage, outcome, reason, unknown} =
      cond do
        second == 300 -> {0, "defer", "window_not_open", 0}
        name == "lapse" -> {1, "inhibit", "discrete_unknown", 256}
        name == "expired" -> {2, "inhibit", "discrete_unknown", 256}
        name == "stale" -> {0, "defer", "pointing_unknown", 4}
        true -> {0, "execute", "ready", 0}
      end

    expected = ShadowFrame.expected(%{row | "shadow" => outcome, "reasons" => [reason]})

    <<^coverage, ^expected::binary-size(82), 1, 1, 511::little-16, ^unknown::little-16,
      labels::binary-size(9), latest::little-64, lo::little-64, hi::little-64,
      _ages::binary-size(72), limits::binary-size(120), 50000::little-64, 0::256,
      battery::little-signed-128, free::little-signed-128, pointing::little-signed-128,
      tracking::little-signed-128, 2>> = bytes

    assert if(unknown == 4, do: tracking == 0, else: tracking > 0)
    assert labels == :binary.copy(<<2>>, 9)
    assert latest == 380 * @second
    assert lo == second * @second
    assert hi == lo + if(coverage == 1, do: 1, else: 0)

    assert for(<<x::little-64 <- limits>>, do: x) ==
             [20000, 20_000_000, 1000, 100, 0, 0] ++ List.duplicate(2 * @second, 9)

    assert {battery, free, pointing} == {19000, 19_000_000, if(unknown == 4, do: 0, else: 50)}
    # Score the recorded plant independently. Constant axial acceleration
    # makes the velocity zero and the two endpoints the only extrema.
    peak =
      for k <- second..(second + 9) do
        [theta, w, _, _, _, _, _, next] = floats(binary_part(plant, 48 * k, 64))
        a = next - w
        times = if a != 0 and -w / a > 0 and -w / a < 1, do: [0, -w / a, 1], else: [0, 1]
        Enum.max(for t <- times, do: abs(theta + t * (w + a * t / 2)))
      end

    actual = Enum.max(peak) * @degrees * 1.0e6
    if outcome == "execute", do: assert(actual <= 50_000 - tracking)
    ground = ShadowStudy.ground(put_in(row, ["truth", "tracking"], actual))
    assert ground == if(second == 300, do: "defer", else: "execute")
    assert ShadowStudy.rank(outcome) <= ShadowStudy.rank(ground)
    outcome
  end

  defp check_orbit(
         <<_reports::binary-size(20), 1, valid, quality, 1, _counts::binary-size(12),
           sample::little-64, through::little-64, _gps::binary-size(16), pv::binary-size(48),
           _factor::binary-size(168)>>,
         truth,
         k,
         name
       ) do
    assert sample == k * @second
    assert {valid, quality} == if(k == 360 and name == "expired", do: {0, 1}, else: {1, 2})

    last =
      cond do
        name == "expired" -> 0
        name in ["exact", "lapse"] -> min(60, k)
        true -> k
      end

    assert through == (last + 300) * @second
    {p, v} = Enum.split(floats(pv), 3)
    {r, u} = Enum.split(floats(binary_part(truth, div(k, 60) * 48, 48)), 3)
    {1000 * distance(p, r), 1000 * distance(v, u)}
  end

  defp check(name, <<"OUT", 4, rows::binary>>, <<orbit::binary-size(336), plant::binary>>) do
    <<_::binary-size(2658), inputs::binary>> = Replay.read("input")
    initial = {rows, 0.04, 0.0, 0.0, 0.0, [], 0.0, 0.0}

    {<<>>, _, _, _, _, errors, peak, knowledge} =
      Enum.reduce(0..370, initial, fn k, {bytes, angle, rate, h1, h2, errors, peak, knowledge} ->
        <<mode, _requested_body::binary-size(24), reaction::binary-size(24),
          _requests::binary-size(32), limited::binary-size(32), 0::32, 0::32, stamp::little-64,
          0::64, _indications::binary-size(10), rest::binary>> = bytes

        expected_mode =
          cond do
            k == 370 -> 1
            k == 360 and name == "stale" -> 2
            true -> 0
          end

        assert stamp == k * @second
        assert mode == expected_mode

        {rest, errors} =
          if rem(k, 60) == 0 do
            <<nav::binary-size(284), rest::binary>> = rest
            {rest, [check_orbit(nav, orbit, k, name) | errors]}
          else
            {rest, errors}
          end

        {rest, outcome} =
          if k in [300, 360] do
            <<decision::binary-size(419), rest::binary>> = rest
            {rest, check_shadow(k, name, decision, plant)}
          else
            {rest, nil}
          end

        [theta, w, +0.0, +0.0, a, b] = floats(binary_part(plant, 48 * k, 48))
        <<bound::little-64, q::binary-size(32)>> = binary_part(inputs, 309 * k + 33, 40)
        [scalar, +0.0, +0.0, z] = floats(q)
        error = abs(2 * :math.atan2(z, scalar) - theta) * @degrees * 1.0e6
        assert bound == 50

        if outcome == "execute" do
          assert error <= bound
          if name == "nominal", do: assert(elem(hd(errors), 0) <= 50.0)
        end

        # Fault edits replay fixed sensor messages. Only the original is a closed loop.
        if name == "nominal" do
          assert_in_delta theta, angle, 1.0e-12
          assert_in_delta w, rate, 1.0e-12
          assert_in_delta a, h1, 1.0e-12
          assert_in_delta b, h2, 1.0e-12
          assert abs(5 * w + a + b) < 1.0e-12 and max(abs(a), abs(b)) < 0.2
          assert error <= bound
        end

        [ux, uy, u, v] = floats(limited)
        [tx, ty, torque] = floats(reaction)
        assert Enum.all?([ux, uy, tx, ty], &(&1 == 0.0))
        assert_in_delta torque, -u - v, 1.0e-15
        dt = if k == 370, do: 0, else: 1
        next = rate + dt * torque / 5
        peak = if k >= 360, do: max(peak, abs(theta) * @degrees), else: peak

        {rest, angle + dt * (rate + next) / 2, next, h1 + dt * u, h2 + dt * v, errors, peak,
         max(error, knowledge)}
      end)

    if name == "nominal" and System.get_env("OBSERVATION_TIME") == "1" do
      IO.inspect({Enum.reverse(errors), peak, knowledge},
        label: "orbit m and m/s, collection peak deg, knowledge microdeg"
      )
    end
  end

  test "ground facts, containment and truth isolation" do
    truth = Replay.read("truth")
    output = Replay.standalone("nominal")
    assert output == Replay.read("output")
    check("nominal", output, truth)

    assert_raise ExUnit.AssertionError, fn ->
      check("nominal", output, corrupt_execute(truth))
    end

    <<prefix::binary-size(17856), _::binary-size(8), rest::binary>> = truth

    assert_raise ExUnit.AssertionError, fn ->
      check(
        "exact",
        Replay.standalone("exact"),
        <<prefix::binary, 0.01::little-float-64, rest::binary>>
      )
    end

    assert Replay.standalone("nominal") == output

    for name <- ~w(exact lapse expired stale rate fix),
        do: check(name, Replay.standalone(name), truth)

    assert Replay.standalone("before") == <<"ERR", 4, 1>>
    assert Replay.standalone("overflow") == <<"ERR", 4, 2>>
  end

  defp corrupt_execute(<<prefix::binary-size(288), _::binary-size(8), rest::binary>>),
    do: <<prefix::binary, 0.0::little-float-64, rest::binary>>

  test("local supervised replays agree with standalone", %{dir: dir}, do: placement(:local, dir))

  @tag :integration
  test("both loopback workers replay every recording", %{dir: dir}, do: placement(:peers, dir))

  defp recordings(pools, dir, kind) do
    rows = File.read!(Path.join(@fixture, "wheels.sha256")) |> String.split("\n", trim: true)
    assert length(rows) == 114

    for line <- rows do
      [id, input_hash, output_hash] = String.split(line)
      path = Path.join(dir, id)
      input = File.read!(path <> ".in")
      expected = File.read!(path <> ".out")
      assert Base.encode16(:crypto.hash(:sha256, input), case: :lower) == input_hash
      assert Base.encode16(:crypto.hash(:sha256, expected), case: :lower) == output_hash
      assert Replay.standalone("nominal", path <> ".in") == expected

      for opts <- [[lanes: 1, chunk: 1], [lanes: 2, chunk: 2, order: {:shuffle, 42}]] do
        report = Replay.recorded(pools, input, expected, opts)
        assert report.status == :complete
        assert length(report.rows) == 4
        assert MapSet.new(report.rows, & &1.worker) == MapSet.new(pools, &node/1)
        digest = Replay.digest(expected)
        assert Enum.all?(report.rows, &(&1.digest == digest))

        if System.get_env("OBSERVATION_TIME") == "1" do
          assert report.per_second >= 10

          IO.inspect(
            {kind, id, opts[:chunk], report.wall_us, Enum.sum_by(report.rows, & &1.input_bytes),
             Enum.sum_by(report.rows, & &1.result_bytes)},
            label: "wheels"
          )
        end
      end
    end
  end

  defp moving(pools, dir) do
    moving(pools, dir, 0..6, "nadir")
    moving(pools, dir, 7..12, "convergence")
    moving(pools, dir, 13..29, "field")

    if prepared = System.get_env("DISTURBED_RECORDINGS") do
      moving(pools, prepared, 30..37, "disturbed")
    end
  end

  defp moving(pools, dir, ids, name) do
    rows =
      for id <- ids do
        path = Path.join(dir, "nadir-#{id}")
        input = File.read!(path <> ".in")
        expected = File.read!(path <> ".out")
        assert Replay.standalone("nadir", path <> ".in") == expected
        report = Replay.recorded(pools, input, expected, selector: "nadir", lanes: 1, chunk: 1)
        assert report.status == :complete
        assert MapSet.new(report.rows, & &1.worker) == MapSet.new(pools, &node/1)
        digest = Replay.digest(expected)
        assert Enum.all?(report.rows, &(&1.digest == digest))

        for second <- [300, 360] do
          # One status and ten reference words precede each observation row.
          offset =
            (second + 1) * 228 + (div(second, 60) + 1) * 284 + 1 +
              if(second == 360, do: 419, else: 0)

          <<outcome, _::binary-size(400), margin::little-signed-128, 2>> =
            binary_part(expected, offset, 418)

          row = ObservationPlan.moving(second)
          assert ShadowStudy.ground(row) == if(second == 300, do: "defer", else: "execute")

          assert outcome ==
                   if(
                     second == 360 and
                       (id in [0, 7, 11] or id in 13..19 or id == 30 or id in 34..37),
                     do: 2,
                     else: if(id in [6, 12, 23, 29] and second == 360, do: 0, else: 1)
                   )

          if outcome == 2, do: assert(margin > 0)
        end

        hashes =
          for bytes <- [input, expected],
              do: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)

        Enum.join([id | hashes], " ") <> "\n"
      end

    path = Path.join(@fixture, name <> ".sha256")
    if System.get_env("UPDATE_NADIR") == "1", do: File.write!(path, rows)
    assert File.read!(path) == IO.iodata_to_binary(rows)
  end

  defp matched(pools, dir) do
    ids =
      for design <- ~w(L S),
          scenario <- ~w(nominal primary350 reset),
          arm <- 0..1,
          do: "matched-#{design}-#{scenario}-#{arm}"

    sensor_recordings(pools, dir, "matched", ids)

    verified =
      for scenario <- ~w(diagonal nominal pre2), arm <- 0..1, do: "verified-#{scenario}-#{arm}"

    sensor_recordings(pools, dir, "verified", verified)

    cross =
      for scenario <- ~w(nominal d2 step32-365), arm <- 0..1, do: "cross-#{scenario}-#{arm}"

    sensor_recordings(pools, dir, "cross", cross)
  end

  defp sensor_recordings(pools, dir, name, ids) do
    rows = File.read!(Path.join(@fixture, name <> ".sha256")) |> String.split("\n", trim: true)
    assert Enum.map(rows, &hd(String.split(&1))) == ids

    for row <- rows do
      [id, input_hash, output_hash] = String.split(row)
      path = Path.join(dir, id)
      input = File.read!(path <> ".in")
      expected = File.read!(path <> ".out")
      assert Base.encode16(:crypto.hash(:sha256, input), case: :lower) == input_hash
      assert Base.encode16(:crypto.hash(:sha256, expected), case: :lower) == output_hash
      assert Replay.standalone("nominal", path <> ".in") == expected
      report = Replay.recorded(pools, input, expected, lanes: 1, chunk: 1)
      assert report.status == :complete
      assert MapSet.new(report.rows, & &1.worker) == MapSet.new(pools, &node/1)
      digest = Replay.digest(expected)
      assert Enum.all?(report.rows, &(&1.digest == digest))
    end
  end

  defp candidates(pools) do
    for scenario <- ~w(nominal step), arm <- ~w(single pair) do
      id = "#{scenario}-#{arm}"
      tape = if scenario == "nominal", do: "nominal-input", else: id <> "-input"
      selector = if id == "nominal-single", do: "single", else: "nominal"
      input = Replay.read(tape)
      expected = Replay.read(id <> "-output")
      assert Replay.standalone(selector, Replay.fixture(tape)) == expected
      report = Replay.recorded(pools, input, expected, selector: selector, lanes: 1, chunk: 1)
      assert report.status == :complete
      assert MapSet.new(report.rows, & &1.worker) == MapSet.new(pools, &node/1)
      digest = Replay.digest(expected)
      assert Enum.all?(report.rows, &(&1.digest == digest))
    end
  end

  test "both candidate assessments defer for the expected reasons" do
    for id <- ~w(nominal-single nominal-pair step-single step-pair) do
      bytes = Replay.read(id <> "-output")

      for k <- [300, 360] do
        # Include the current row, minute records, forecast, coverage and any prior assessment.
        offset = (k + 1) * 215 + (div(k, 60) + 1) * 284 + 97 + if(k == 360, do: 515, else: 0)

        <<1, reasons::little-32, _::binary-size(81), unknown::little-16, _::binary>> =
          binary_part(bytes, offset, 418)

        {expected, mask} =
          cond do
            k == 300 -> {~w(window_not_open pointing_insufficient tracking_insufficient), 0}
            id == "step-pair" -> {~w(pointing_unknown), 4}
            true -> {~w(pointing_insufficient tracking_insufficient), 0}
          end

        row = ObservationPlan.candidate(k)

        <<1, expected_reasons::little-32, _::binary>> =
          ShadowFrame.expected(%{row | "shadow" => "defer", "reasons" => expected})

        assert {reasons, unknown} == {expected_reasons, mask}
      end
    end
  end

  test "complete candidate facts isolate the two attitude checks" do
    for {second, expected} <- [{300, "defer"}, {360, "execute"}] do
      row = ObservationPlan.candidate(second)
      assert ShadowStudy.ground(row) == expected
      assert ShadowStudy.ground(put_in(row, ["truth", "tracking"], 50_000)) == "defer"
      assert row["grant"]["pointing"] == 15_000
      assert row["params"]["pointing"] == 15_000
    end
  end

  defp placement(kind, dir) do
    selectors = Replay.cases()
    expected = Map.new(Enum.uniq(selectors), fn s -> {s, Replay.digest(Replay.standalone(s))} end)

    AttitudeBaseline.with_workers(kind, fn pools ->
      moving(pools, dir)
      candidates(pools)
      matched(pools, dir)
      recordings(pools, dir, kind)

      for opts <- [[lanes: 1, chunk: 1], [lanes: 2, chunk: 2, order: {:shuffle, 42}]] do
        report = Replay.run(pools, selectors, opts)
        assert report.status == :complete
        assert length(report.rows) == length(selectors)

        for row <- report.rows do
          assert row.status == :ok
          assert row.digest == expected[Enum.at(selectors, row.index)]
        end

        if opts[:chunk] == 1 do
          assert Enum.map(Enum.take(report.rows, 2), & &1.worker) |> Enum.uniq() ==
                   Enum.map(pools, &node/1)
        end

        if System.get_env("OBSERVATION_TIME") == "1" do
          assert report.per_second >= 10

          IO.inspect(
            {kind, opts, Map.take(report, [:wall_us, :per_second, :p50_us, :p99_us]),
             Enum.map(report.rows, & &1.timings_us.startup),
             Enum.sum_by(report.rows, & &1.input_bytes),
             Enum.sum_by(report.rows, & &1.result_bytes)},
            label: "placement"
          )
        end
      end

      if System.get_env("OBSERVATION_TIME") == "1" do
        steady =
          Task.async_stream(
            pools,
            fn pool -> :erpc.call(node(pool), Replay, :steady, [1000], 30000) end,
            timeout: 35000
          )

        for result <- steady do
          {:ok, metrics} = result
          assert metrics.digest == expected["nominal"]
          IO.inspect(metrics, label: "persistent")
        end

        IO.inspect(Replay.rss(System.pid()), label: "coordinator KiB")
      end
    end)
  end
end
