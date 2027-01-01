defmodule FixedObservation do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  @second 1_000_000_000
  @degrees 180.0e6 / :math.pi()

  def hash(path), do: :crypto.hash(:sha256, File.read!(path)) |> Base.encode16(case: :lower)

  def run(job) do
    for {path, digest} <- job.identity, do: assert(hash(path) == digest)
    {kind, name} = job.name
    {bytes, 0} = System.cmd(job.binary, [kind, name])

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

    {<<>>, scores} =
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
          row = Map.fetch!(job.plan, k)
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
    %{name: job.name, trace: :crypto.hash(:sha256, bytes), scores: scores, gaps: gaps}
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

  defp assess(name, s, frame, reply, peak, row) do
    {coverage, outcome, reason} =
      cond do
        s.at == 300 * @second -> {0, "defer", "window_not_open"}
        name == "lapse" -> {1, "inhibit", "discrete_unknown"}
        name == "expired" -> {2, "inhibit", "discrete_unknown"}
        name == "stale" -> {0, "defer", "pointing_unknown"}
        true -> {0, "execute", "ready"}
      end

    expected = ShadowFrame.expected(%{row | "shadow" => outcome, "reasons" => [reason]})

    <<^coverage, ^expected::binary-size(82), _::binary-size(319), margin::little-signed-128, 2>> =
      reply

    <<_::binary-size(504), lo::little-64, hi::little-64, _::binary>> = frame
    assert lo == s.at and hi == lo + if(coverage == 1, do: 1, else: 0)

    if outcome == "execute" do
      assert s.mode == 0 and abs(s.measured - s.q) * @degrees <= 50
      assert margin > 0 and peak <= 50_000 - margin
    end

    ground = ShadowStudy.ground(put_in(row, ["truth", "tracking"], peak))
    assert ShadowStudy.rank(outcome) <= ShadowStudy.rank(ground)
    {outcome, ground, peak, margin}
  end
end
