defmodule Orbital.Astro.Environment.Ephemeris.Analytic do
  @moduledoc false
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime}
  alias Ephemeris.Segment

  def prepare(target, source, {start, stop} = window, opts, {step, degree}, evaluate) do
    outputs = Keyword.get(opts, :outputs, :state)
    conversion = Keyword.get(opts, :time_options, [])
    %{"starts_at_s" => a, "ends_at_s" => b} = source["coverage"]

    with true <-
           Keyword.keys(opts) -- [:outputs, :time_options, :axes] == [] and
             Keyword.get(opts, :axes, :eci_j2000) == :eci_j2000 and outputs in [:position, :state],
         {:ok, lo, hi} <- Ephemeris.window(window, conversion),
         true <- lo <= hi,
         :ok <- check(target, lo, a, b),
         :ok <- check(target, hi, a, b) do
      first = floor(lo / step)
      transform = transform(degree + 1)

      records =
        for i <- first..floor(hi / step) do
          record((i + 0.5) * step, step / 2, transform, evaluate, outputs)
        end

      grid = %{"origin_s" => 0, "step_s" => step, "degree" => degree}

      identity =
        {source["model"], grid, lo, hi, outputs}
        |> :erlang.term_to_binary([:deterministic])
        |> then(&:crypto.hash(:sha256, &1))
        |> Base.encode16(case: :lower)

      provenance =
        source
        |> Map.merge(EphemerisTime.evidence([start.scale, stop.scale], conversion))
        |> Map.merge(%{"grid" => grid, "prepared_sha256" => identity})

      {:ok,
       %Ephemeris{
         target: target,
         observer: 399,
         axes: :eci_j2000,
         outputs: outputs,
         lo: lo,
         hi: hi,
         pieces: [{lo, hi, true, true, [{0, step, first, List.to_tuple(records)}]}],
         identity: identity,
         provenance: provenance
       }}
    else
      false -> {:error, :invalid_ephemeris_configuration}
      error -> error
    end
  end

  defp check(_, t, a, b) when t >= a and t <= b, do: :ok
  defp check(target, t, _, _), do: {:error, {:outside_ephemeris_coverage, target, 399, t}}

  # Discrete cosine transform at roots of T_n, shared by every record.
  defp transform(n) do
    angles = for j <- 0..(n - 1), do: (j + 0.5) * :math.pi() / n

    rows =
      for k <- 0..(n - 1) do
        scale = if k == 0, do: 1 / n, else: 2 / n
        for theta <- angles, do: scale * :math.cos(k * theta)
      end

    {Enum.map(angles, &:math.cos/1), rows}
  end

  defp record(mid, radius, {nodes, rows}, evaluate, outputs) do
    samples = Enum.map(nodes, &evaluate.(mid + radius * &1))

    axes =
      for i <- 0..2 do
        values = Enum.map(samples, &elem(&1, i))
        Enum.map(rows, &dot(&1, values, 0.0))
      end

    Segment.fitted_record(mid, radius, axes, outputs)
  end

  defp dot([], [], acc), do: acc
  defp dot([w | ws], [v | vs], acc), do: dot(ws, vs, acc + w * v)
end
