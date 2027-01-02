defmodule FixedObservation do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  @second 1_000_000_000
  @degrees 180.0e6 / :math.pi()

  def hash(path), do: :crypto.hash(:sha256, File.read!(path)) |> Base.encode16(case: :lower)

  def run(job) do
    for {path, digest} <- job.identity, do: assert(hash(path) == digest)
    {kind, id} = job.name
    name = Map.get(job, :physical, id)
    {bytes, 0} = System.cmd(job.binary, [kind, id])

    <<n::little-32, states::binary-size(n * 105), frames::binary-size(2064), trace::binary>> =
      bytes

    assert n == if(name == "partial", do: 372, else: 371)

    rows =
      for <<at::little-64, mode, values::binary-size(96) <- states>> do
        [q, w, hx, hy, h, j, tx, ty, c, d, qw, qz] =
          for <<x::little-float-64 <- values>>, do: x

        assert [hx, hy, tx, ty] == [0.0, 0.0, 0.0, 0.0]

        %{
          at: at,
          mode: mode,
          q: q,
          w: w,
          h: h,
          j: j,
          c: c,
          d: d,
          measured: 2 * :math.atan2(qz, qw)
        }
      end

    peaks = reconstruct(rows)

    {audit, scores} =
      Enum.reduce(Enum.with_index(rows), {trace, []}, fn {s, k}, {data, scores} ->
        <<mode, _::binary-size(136), rest::binary>> = data
        assert mode == s.mode
        assert s.at == min(k * @second, 370_500_000_000)

        rest =
          if rem(k, 60) == 0 do
            <<_::binary-size(36), sample::little-64, expiry::little-64, _::binary-size(232),
              tail::binary>> = rest

            last =
              cond do
                name == "expired" -> 0
                name in ["exact", "lapse"] -> min(k, 60)
                true -> k
              end

            assert sample == s.at and expiry == (last + 300) * @second
            tail
          else
            rest
          end

        if k in [300, 360] do
          <<reply::binary-size(419), tail::binary>> = rest
          frame = binary_part(frames, if(k == 300, do: 0, else: 1032), 1032)
          peak = Enum.slice(peaks, k, 10) |> Enum.max()
          row = FixedAdvisory.view(job, k, Map.fetch!(job.plan, k))
          {tail, [assess(name, s, frame, reply, peak, row) | scores]}
        else
          {rest, scores}
        end
      end)

    gaps = for %{mode: m, at: t} <- Enum.slice(rows, 360, 10), m != 0, do: div(t, @second)

    expected_gaps =
      case name do
        "outage" -> [363, 364, 365]
        "stale" -> [360]
        _ -> []
      end

    assert gaps == expected_gaps
    [{_, prediction} | _] = scores
    releases = FixedAdvisory.check(job, audit, prediction)

    %{
      name: job.name,
      releases: releases,
      trace: :crypto.hash(:sha256, bytes),
      scores: Enum.map(scores, &elem(&1, 0)),
      gaps: gaps
    }
  end

  # Reconstruct from initial conditions and actual applied torques, without
  # using plant states to reset accumulated error or the decision projection.
  defp reconstruct(rows) do
    holds = Enum.chunk_every(rows, 2, 1, :discard)
    initial = {0.04, 0.0, 0.0, 0.0}

    {peaks, _} =
      Enum.map_reduce(holds, initial, fn [s, next], {q, w, h, j} ->
        dt = (next.at - s.at) / @second
        assert dt in [0.5, 1.0]
        assert abs(s.q - q) <= 1.0e-12 and abs(s.w - w) <= 1.0e-14
        assert abs(s.h - h) <= 1.0e-15 and abs(s.j - j) <= 1.0e-15
        assert abs(5 * s.w + s.h + s.j) < 1.0e-12
        assert max(abs(s.c), abs(s.d)) <= 0.02
        if s.mode != 0, do: assert(s.c == 0 and s.d == 0)
        a = -(s.c + s.d) / 5
        at = fn t -> q + t * (w + t * a / 2) end
        extrema = if a != 0 and -w / a > 0 and -w / a < dt, do: [0, dt, -w / a], else: [0, dt]
        peak = Enum.max(for t <- extrema, do: abs(at.(t)) * @degrees)
        state = {at.(dt), w + dt * a, h + dt * s.c, j + dt * s.d}
        {angle, rate, left, right} = state
        assert abs(next.q - angle) <= 1.0e-12 and abs(next.w - rate) <= 1.0e-14
        assert abs(next.h - left) <= 1.0e-15 and abs(next.j - right) <= 1.0e-15
        assert max(abs(left), abs(right)) < 0.2
        {peak, state}
      end)

    assert List.last(rows).mode == 1
    peaks
  end

  defp assess(name, s, frame, reply, peak, v) do
    row = v.row
    resources = FixedAdvisory.resources(v)

    {coverage, outcome, reason} =
      cond do
        s.at == 300 * @second -> {0, "defer", "window_not_open"}
        name == "lapse" -> {1, "inhibit", "discrete_unknown"}
        name == "expired" -> {2, "inhibit", "discrete_unknown"}
        name == "stale" -> {0, "defer", "pointing_unknown"}
        true -> {0, "execute", "ready"}
      end

    {outcome, reasons} =
      cond do
        v.foreign -> {"inhibit", ["authorization_conflict"]}
        resources.reasons != [] -> {"defer", resources.reasons}
        true -> {outcome, [reason]}
      end

    prefix = ShadowFrame.expected(%{row | "shadow" => outcome, "reasons" => reasons})
    stale = reason == "pointing_unknown"
    width = if coverage == 1, do: 1, else: 0
    now = s.at
    hi = now + width
    sample = if stale, do: now - @second, else: now

    # Frozen from axial pose and gyro inputs, independently of SHDW.
    # A one-nanosecond extension needs the eleventh growth step.
    {angle, speed, growth} =
      cond do
        now == 300 * @second -> {24, 14, 94}
        stale -> {0, 0, 0}
        width == 1 -> {13, 11, 109}
        true -> {13, 11, 84}
      end

    through =
      cond do
        coverage != 0 -> 0xFFFFFFFFFFFFFFFF
        name == "expired" -> 300 * @second
        name in ["exact", "lapse"] -> 360 * @second
        true -> now + 300 * @second
      end

    predicted =
      ShadowFrame.encode(row)
      |> replace(512, words([hi]))
      |> replace(736, words([sample, now, now + 1000, angle]))
      |> replace(944, words([through]))
      |> replace(976, words([50]))
      |> replace(986, if(stale, do: <<1>>, else: <<2>>))
      |> replace(992, if(coverage == 0, do: <<2>>, else: <<1>>))
      |> replace(1008, words([speed, growth]))

    predicted =
      Enum.reduce([0, 1], predicted, fn i, bytes ->
        if Enum.at(v.binding, i) == 0 do
          replace(bytes, 672 + 32 * i, words([now - Enum.at(v.ages, i), now - @second]))
        else
          replace(bytes, 672 + 32 * i, <<0::256>>)
        end
      end)

    predicted = if v.foreign, do: replace(predicted, 256, "B"), else: predicted
    compare(v.id, now, :frame, predicted, frame)

    # Present but invalid evidence still carries an age.
    unknown =
      cond do
        stale -> 4
        coverage != 0 -> 256
        true -> 0
      end

    ages = Enum.map(v.ages, &(&1 + width)) ++ [hi - sample | List.duplicate(@second + width, 6)]
    unknown = unknown + resources.unknown
    limits = [20_000, 20_000_000, 1000, 100, 0, 0] ++ List.duplicate(2 * @second, 9) ++ [50_000]
    # At exactly ten seconds the linear and quadratic contributions
    # are integral. One more ns rounds each up by one independently.
    bound = angle + 50 + 10 * speed + 50 * growth + 2 * width
    {knowledge, margin} = if stale, do: {0, 0}, else: {50, 50_000 - bound}

    expected =
      IO.iodata_to_binary([
        coverage,
        prefix,
        <<1, 1, resources.mask::little-16, unknown::little-16>>,
        List.duplicate(2, 9),
        words([380 * @second, now, hi] ++ ages ++ limits),
        <<0::256, resources.battery::little-signed-128, resources.recorder::little-signed-128,
          knowledge::little-signed-128, margin::little-signed-128, 2>>
      ])

    expected =
      if v.foreign do
        # An admission conflict retains the submitted foreign slot and has no clock or margins.
        <<coverage, 0, 16::little-32, 0::72, 1, 5, 1, binary_part(predicted, 240, 65)::binary,
          0::size(335 * 8), 2>>
      else
        expected
      end

    compare(v.id, now, :assessment, expected, reply)

    unless stale do
      assert s.mode == 0 and abs(s.measured - s.q) * @degrees <= 50
      assert abs(s.measured) * @degrees <= angle
      assert abs(s.w) * @degrees <= speed
      assert peak < 50_000 and peak <= bound
    end

    ground = ShadowStudy.ground(put_in(row, ["truth", "tracking"], peak))

    if v.id == "false" and now == 360 * @second do
      assert {outcome, ground} == {"execute", "defer"}
    else
      assert ShadowStudy.rank(outcome) <= ShadowStudy.rank(ground)
    end

    <<code, mask::little-32, _::binary>> = prefix
    {{outcome, ground, peak, margin}, {code, mask}}
  end

  defp words(values), do: for(n <- values, into: <<>>, do: <<n::little-64>>)

  defp replace(bytes, at, field) do
    size = byte_size(field)
    <<head::binary-size(^at), _::binary-size(^size), tail::binary>> = bytes
    head <> field <> tail
  end

  def compare(name, now, kind, expected, actual) do
    if expected != actual do
      at = :binary.longest_common_prefix([expected, actual])
      show = fn b -> if at < byte_size(b), do: :binary.at(b, at), else: :end end

      flunk(
        "#{name} at #{now} ns #{kind} byte #{at}: expected #{show.(expected)}, got #{show.(actual)}"
      )
    end
  end
end
