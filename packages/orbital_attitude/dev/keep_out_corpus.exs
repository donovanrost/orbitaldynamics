# MIX_ENV=prod mix run dev/keep_out_corpus.exs
Code.require_file("keep_out_truth.exs", __DIR__)

defmodule DetourExperiment do
  alias Orbital.Attitude.Motion
  alias Motion.{KeepOut, Cone}
  alias Orbital.Foundation.{Quaternion, Vector3}
  @limits %{max_rate_deg_s: 5, max_accel_deg_s2: 2, settling_s: 0}
  @x {1, 0, 0}

  defp rand(n), do: :rand.uniform() * n

  defp axis do
    z = rand(2) - 1
    t = rand(2 * :math.pi())
    r = :math.sqrt(1 - z * z)
    {r * :math.cos(t), r * :math.sin(t), z}
  end

  defp q(n), do: Quaternion.increment({0, 0, n})

  defp pose(q, t, w),
    do: %{
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(w),
      "epoch_s" => t
    }

  defp spin, do: Vector3.scale(axis(), rand(1))

  defp rule(id, axis, u, min, max),
    do: %{id: to_string(id), axis: axis, reference: u, low: min, high: max}

  defp scenario(i) when i <= 150 do
    radius = Enum.at([5, 30, 66], rem(i, 3))
    angle = radius + 1 + rand(87 - radius)

    {pose(q(-angle), 0, {0, 0, 0}), pose(q(angle), 120, {0, 0, 0}),
     [rule("cap", @x, @x, radius, 180)]}
  end

  defp scenario(i) do
    axes = for _ <- 1..:rand.uniform(3), do: axis()

    rules =
      for j <- 1..:rand.uniform(4) do
        b = Enum.at(axes, rem(j - 1, length(axes)))

        case :rand.uniform(4) do
          1 -> rule(j, b, axis(), 5, 180)
          2 -> rule(j, b, axis(), 66, 180)
          3 -> rule(j, b, axis(), 10, 180)
          4 -> rule(j, b, axis(), 0, 30 + rand(30))
        end
      end

    a = Quaternion.increment(Vector3.scale(axis(), rand(180)))
    b = Quaternion.increment(Vector3.scale(axis(), rand(180)))

    rules =
      if rem(i, 5) == 0 do
        mid =
          Quaternion.multiply(Quaternion.increment(Vector3.scale(Quaternion.delta(a, b), 0.5)), a)

        u = Quaternion.rotate(mid, hd(axes))
        speed = 0.0001

        ref = fn {x, y} ->
          {:ok, Quaternion.rotate(q(speed * ((x + y) / 2 - 60)), u), 0, 0, speed * (y - x) / 2}
        end

        [rule(1, hd(axes), ref, 5, 180) | tl(rules)]
      else
        rules
      end

    {pose(a, 0, spin()), pose(b, 120, spin()), rules}
  end

  # Dijkstra over a separate random SO(3) roadmap. Edge weights include
  # acceleration and braking. Certify each phase with the legacy extrema API.
  defp oracle(a, b, c) do
    nodes =
      for i <- 1..48, into: %{0 => b} do
        {i, pose(Quaternion.increment(Vector3.scale(axis(), rand(180))), 120, {0, 0, 0})}
      end

    visit(%{-1 => {0, a}}, nodes, c)
  end

  defp visit(frontier, nodes, c) do
    case Enum.min_by(frontier, fn {_, {t, _}} -> t end, fn -> nil end) do
      nil ->
        nil

      {0, {t, _}} ->
        t

      {i, {t, p}} ->
        nodes = Map.delete(nodes, i)

        f =
          Enum.reduce(nodes, Map.delete(frontier, i), fn {j, dest}, acc ->
            {:ok, edge} = Motion.transition(Map.put(p, "epoch_s", 0), dest, @limits)
            cost = t + edge["required_s"]

            if cost <= 120 and cost < elem(Map.get(acc, j, {:infinity, nil}), 0) and
                 Enum.all?(edge["phases"], fn phase ->
                   phase["ends_after_s"] == phase["starts_after_s"] or
                     case Cone.extrema(phase, 0, c.axis, c.reference) do
                       {lo, hi} -> lo >= c.low and hi <= c.high
                       _ -> false
                     end
                 end), do: Map.put(acc, j, {cost, dest}), else: acc
          end)

        visit(f, nodes, c)
    end
  end

  defp stats(xs) do
    data = Enum.sort(xs)
    for p <- [0, 0.5, 0.95, 0.99, 1], do: Enum.at(data, round((length(data) - 1) * p))
  end

  def run do
    :rand.seed(:exsss, {813, 471, 52})

    rows =
      Stream.map(Stream.iterate(1, &(&1 + 1)), fn i ->
        {a, b, rules} = scenario(i)
        {:ok, fixed} = Motion.transition(a, b, @limits)
        # Include short gaps while preserving feasibility of the eigenaxis reference.
        b =
          if i > 150 and rem(i, 7) == 0,
            do: Map.put(b, "epoch_s", fixed["required_s"] + 0.1),
            else: b

        {:ok, fixed} = Motion.transition(a, b, @limits)
        limits = Map.put(@limits, :keep_out, KeepOut.new!(rules))
        {us, result} = :timer.tc(fn -> Motion.transition(a, b, limits) end)
        oracle = if i <= 150, do: oracle(a, b, hd(rules))

        case result do
          {:ok, ^fixed} ->
            {:clear, nil, nil, nil, us, oracle}

          {:ok, p} ->
            m = KeepOutTruth.verify(p, rules)

            {:detoured, p["required_s"] / fixed["required_s"], m,
             if(oracle, do: p["required_s"] / oracle), us, oracle}

          {:infeasible, e} ->
            why = e["keep_out"]
            blocker = why["best_failed_rule_id"]

            other =
              cond do
                not is_binary(blocker) -> :untested
                blocker == why["rule_id"] -> :seed
                true -> :different
              end

            dims = {length(rules), length(Enum.uniq_by(rules, & &1.axis)), other}
            {e["reason"], dims, nil, nil, us, oracle}
        end
      end)
      |> Stream.reject(fn {outcome, _, _, _, _, _} ->
        outcome in ["endpoint_in_cone", "brake_or_ramp_violates"]
      end)
      |> Enum.take(10_000)

    IO.inspect(Enum.frequencies_by(rows, &elem(&1, 0)), label: "outcomes")
    failures = for {outcome, dims, _, _, _, _} <- rows, is_binary(outcome), do: {outcome, dims}

    IO.inspect(Enum.frequencies(failures),
      label: "refusals by cones, boresights and blocking rule"
    )

    IO.inspect(Enum.count(rows, &is_number(elem(&1, 5))), label: "oracle feasible")
    IO.inspect(Enum.count(rows, &is_number(elem(&1, 3))), label: "both feasible")

    for {field, label} <- [
          {1, "duration ratio"},
          {2, "sampled minimum deg"},
          {3, "oracle ratio"},
          {4, "detour us"}
        ] do
      IO.inspect(
        stats(
          for row <- rows,
              elem(row, 0) == :detoured,
              is_number(elem(row, field)),
              do: elem(row, field)
        ),
        label: label,
        charlists: :as_lists
      )
    end
  end
end

DetourExperiment.run()
