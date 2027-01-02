defmodule FixedAdvisory do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.Resources.{ResourceProjection, ResourceStateTrace}

  @second 1_000_000_000
  @now 360 * @second
  @max 0xFFFFFFFFFFFFFFFF

  # Complete facts are not embedded in the caller's measurement choices.
  defp truth(id) do
    cond do
      id == "realized" -> {30_000, 65_000_000}
      id in ~w(actual planned mixed false) -> {30_000, 95_000_000}
      id == "exhausted" -> {0, 95_000_000}
      id == "minimum" -> {30_000, 50_000_000}
      id == "short" -> {29_999, 50_000_000}
      true -> {50_000, 50_000_000}
    end
  end

  defp projection(id) when id in ~w(realized actual planned mixed false) do
    initial = %{
      spacecraft_id: "sat",
      storage_used_mb: 95,
      storage_capacity_mb: 100,
      battery_energy_used_wh: 9,
      battery_capacity_wh: 10
    }

    image = %{
      spacecraft_id: "sat",
      type: "observe",
      id: "image",
      starts_at_s: 2,
      estimated_storage_mb: 10,
      estimated_energy_used_wh: 3
    }

    contact = %{
      spacecraft_id: "sat",
      type: "downlink",
      id: "service",
      starts_at_s: 1,
      estimated_throughput_mb: 30,
      actual_data_volume_mb: 0,
      allocation_status: "allocated",
      approval_status: "approved",
      estimated_energy_used_wh: 2
    }

    [plan] = ResourceProjection.report([image, contact], [initial])["projected_resources"]

    assert {plan["projected_storage_used_mb"], plan["projected_storage_overflow_mb"],
            plan["projected_battery_energy_used_wh"]} == {75, 0, 14}

    # An independent service receipt, never the offered volume or the new readback.
    delivered = if id == "realized", do: 30, else: 0

    service = %{
      spacecraft_id: "sat",
      type: "downlink",
      id: "receipt",
      start_s: 0,
      end_s: 1,
      resource_effects: %{data_removed_mb: delivered}
    }

    [step] = ResourceStateTrace.trace([service], initial)["trace_rows"]
    used = step["limit_evidence"]["unconstrained_recorder_used_mb"]
    assert used == 95 - delivered
    assert used * 1_000_000 == elem(truth(id), 1)

    [actual] =
      ResourceProjection.report([image], [%{initial | storage_used_mb: used}])[
        "projected_resources"
      ]

    assert {actual["projected_storage_used_mb"], actual["projected_storage_overflow_mb"]} ==
             if(delivered == 30, do: {75, 0}, else: {100, 5})
  end

  defp projection(_), do: :ok

  # Independent table of admissible fixture observations. Each channel returns
  # disposition, age, and [low, high]. Age includes delivery latency.
  defp channel(tokens, scale) do
    case String.split(tokens, "+") do
      [_, _, _ | _] ->
        {5, 0, nil}

      ["debt-confirmed"] ->
        {3, 0, nil}

      ["-"] ->
        {1, 0, nil}

      [t] when t in ~w(projection planned approved advice debt) ->
        {2, 0, nil}

      ["projection", value] ->
        channel(value, scale)

      [a, b] when a in ~w(other ok) and b in ~w(other ok) and a != b ->
        {4, 0, nil}

      [a, b] when a in ~w(edge ok) and b in ~w(edge ok) ->
        channel("ok", scale)

      [t] when t in ~w(edge old ok) ->
        age = Map.fetch!(%{"edge" => 2 * @second, "old" => 2 * @second + 1, "ok" => @second}, t)
        {0, age, [49 * scale, 51 * scale]}

      [t] ->
        case Integer.parse(t) do
          {v, ""} -> {0, @second, [v, v]}
          _ -> {3, 0, nil}
        end

      _ ->
        {3, 0, nil}
    end
  end

  def view(job, k, row) do
    {id, b, r, h} = Map.get(job, :input, {"legacy", "ok", "ok", "clean"})
    {battery, recorder} = if k == 300, do: {"ok", "ok"}, else: {b, r}
    {bt, ba, bv} = channel(battery, 1000)
    {rt, ra, rv} = channel(recorder, 1_000_000)
    {wh, bytes} = if k == 360, do: truth(id), else: {50_000, 50_000_000}

    row =
      row
      |> put_in(["truth", "battery"], wh)
      |> put_in(["truth", "recorder"], bytes)
      |> put_in(["view", "battery"], bv)
      |> put_in(["view", "recorder"], rv)
      |> put_in(["envelope", "generation"], if(h == "maximum", do: @max - 1, else: 1))

    %{row: row, ages: [ba, ra], binding: [bt, rt], id: id, foreign: h == "foreign" and k == 360}
  end

  def resources(v) do
    [ba, ra] = v.ages
    [bt, rt] = v.binding
    b = if bt == 0 and ba <= 2 * @second, do: hd(v.row["view"]["battery"]) - 30_000
    r = if rt == 0 and ra <= 2 * @second, do: 70_000_000 - List.last(v.row["view"]["recorder"])

    reasons =
      for {name, m} <- [{"battery", b}, {"recorder", r}],
          is_nil(m) or m < 0,
          do: name <> if(is_nil(m), do: "_unknown", else: "_shortfall")

    %{
      battery: b || 0,
      recorder: r || 0,
      reasons: reasons,
      mask: 511 - bit(bt != 0, 1) - bit(rt != 0, 2),
      unknown: bit(is_nil(b), 1) + bit(is_nil(r), 2)
    }
  end

  defp bit(true, n), do: n
  defp bit(false, _), do: 0

  def check(%{input: {id, _, _, h}} = job, bytes, prediction) do
    projection(id)
    v = view(job, 360, job.plan[360])
    [bt, rt] = v.binding
    start = if h == "maximum", do: @max - 1, else: 1
    early = step(1, 1_048_576, 300 * @second, start, start, 0, 0, 0)
    late = steps(h, prediction, start)

    events =
      for <<code, mask::little-32, _::binary>> <- late do
        name = Enum.fetch!(~w(inhibit defer release cut withheld regression), code)
        "#{name}:#{mask}"
      end

    assert events == job.events, id
    all = [early | late]
    releases = Enum.count(late, fn <<code, _::binary>> -> code == 2 end)

    blocked =
      h in ~w(slot high unchanged absent torn corrupt foreign no-floor regression)

    notices =
      for <<code, fields::binary-size(12), _::binary>> <- all,
          code < 3,
          into: <<>>,
          do: <<code, fields::binary>>

    out = if blocked, do: <<>>, else: notices
    expected = IO.iodata_to_binary(["ADV", 1, 0, 0, bt, rt, length(all), releases, 1, all, out])
    FixedObservation.compare(id, @now, :gate, expected, bytes)
    result = System.cmd(job.binary, ["--replay", id])
    assert result == if(blocked or id == "false", do: {"", 2}, else: {out, 0}), id
    releases
  end

  def check(_, <<>>, _), do: 0

  defp step(code, mask, floor, slot, high, used, read, closed) do
    deadline = if code == 1, do: 380 * @second, else: 0

    <<code, mask::little-32, deadline::little-64, floor::little-64, slot::little-64,
      high::little-64, used, read, closed>>
  end

  defp steps(h, prediction, start) do
    cut = fn slot, high, read -> step(3, 0, @now, slot, high, slot - 1, read, 1) end
    stopped = fn slot, high, floor -> step(4, 32, floor, slot, high, slot - 1, 0, 1) end
    consumed = step(0, 128, @now, 2, 2, 1, 0, 0)
    release = step(2, 268_435_456, @now, start + 1, start + 1, 1, 1, 0)

    case h do
      "retry" ->
        [cut.(1, 1, 0), release]

      "slot" ->
        [cut.(2, 1, 0), stopped.(2, 1, @now)]

      "high" ->
        [cut.(1, 2, 0), stopped.(1, 2, @now)]

      "no-floor" ->
        [cut.(1, 1, 0), stopped.(1, 1, @max)]

      "written" ->
        [cut.(2, 2, 0), consumed]

      "lost" ->
        [cut.(2, 2, 1), consumed]

      "duplicate" ->
        [release, consumed]

      "foreign" ->
        [stopped.(1, 1, 300 * @second)]

      "regression" ->
        [step(0, 8192, @now + 1, 1, 1, 0, 0, 0), step(5, 0, @now + 1, 1, 1, 0, 0, 0)]

      mode when mode in ~w(absent torn corrupt unchanged) ->
        read = Map.fetch!(%{"absent" => 2, "torn" => 3, "corrupt" => 4, "unchanged" => 5}, mode)
        [step(4, 32, @now, 2, 2, 1, read, 1)]

      _ ->
        case prediction do
          {2, 268_435_456} -> [release]
          {code, mask} when code in [0, 1] -> [step(code, mask, @now, start, start, 0, 0, 0)]
        end
    end
  end
end
