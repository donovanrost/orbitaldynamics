defmodule Orbital.Attitude.DynamicsOracleTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.Baseline.Corpus
  alias Orbital.Foundation.{Quaternion, Vector3}

  test "independent wheel allocation, limiting, conservation and axial motion" do
    residuals =
      for {name, {model, _, opts}} = entry <- Corpus.cases(),
          %{"output" => %{"rows" => rows, "summary" => summary}} <- [Corpus.record(entry)] do
        holds = Enum.chunk_every(rows, 2, 1, :discard)
        if opts[:tracking] || opts[:wheel_command], do: limits(model.wheels, holds, summary)
        torque = Enum.map(rows, &balance(&1, model.wheels))
        conservation = if name == :nadir, do: [], else: conserved(rows, model)

        motion =
          case name do
            :tie -> axial(holds, 4, 2, 0.0, :tie)
            :regulation -> axial(holds, 4, 2, 0.0, :regulation)
            :capacity -> axial(holds, 2, 0, 0.145, :open)
            _ -> []
          end

        torque ++ conservation ++ motion
      end

    maxima =
      List.flatten(residuals)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {unit, values} -> {unit, Enum.max(values)} end)

    if System.get_env("ATTITUDE_RESIDUALS") == "1", do: IO.inspect(maxima)
    assert maxima.torque <= 1.0e-11
    assert maxima.momentum <= 1.0e-10
    assert maxima.energy <= 1.0e-10
    assert maxima.angle <= 1.0e-10
    assert maxima.rate <= 1.0e-10
  end

  defp sum_axes(wheels, values) do
    Enum.zip(wheels, values)
    |> Enum.reduce({0, 0, 0}, fn {w, u}, acc ->
      Vector3.add(acc, Vector3.scale(w.axis, u))
    end)
  end

  defp balance(row, wheels) do
    request = row["requested_wheel_nm"]
    applied = row["applied_wheel_nm"]
    command = List.to_tuple(row["command_nm"])
    reaction = List.to_tuple(row["reaction_nm"])
    scale = if length(wheels) == 4, do: 0.75, else: 1.0

    allocation =
      for {wheel, u} <- Enum.zip(wheels, request),
          do: abs(u + scale * Vector3.dot(wheel.axis, command))

    errors = [Vector3.norm(Vector3.add(reaction, sum_axes(wheels, applied))) | allocation]

    errors =
      if applied == request,
        do: [Vector3.norm(Vector3.subtract(command, reaction)) | errors],
        else: errors

    {:torque, Enum.max(errors)}
  end

  defp limits(wheels, holds, summary) do
    for {wheel, i} <- Enum.with_index(wheels) do
      stats = Enum.at(summary["wheels"], i)

      clips =
        for [a, b] <- holds do
          dt = b["epoch_s"] - a["epoch_s"]
          h = Enum.at(a["wheel_momentum_nms"], i)
          {u, flags} = limit(wheel, h, Enum.at(a["requested_wheel_nm"], i), dt)
          assert_in_delta u, Enum.at(a["applied_wheel_nm"], i), 1.0e-11
          assert_in_delta h + u * dt, Enum.at(b["wheel_momentum_nms"], i), 1.0e-10
          {dt, flags}
        end

      for cause <- ~w(torque envelope momentum) do
        times = for {dt, flags} <- clips, flags[cause], do: dt
        assert stats[cause] == [length(times), Enum.sum(times)]
      end
    end
  end

  # The corpus uses a flat rating or a two-segment curve, with its knee at half speed.
  defp limit(w, h, demand, dt) do
    sign = if demand < 0, do: -1, else: 1
    rated = min(abs(demand), w.rated)
    remaining = w.cap - sign * h
    reach = min(w.cap, sign * h + dt * rated)

    bound =
      case w.curve do
        [] ->
          w.rated

        [{_, top}, {knee, _}, {last, bottom}] ->
          top - (top - bottom) * max(0, reach / w.rotor - knee) / (last - knee)
      end

    motor = min(rated, bound)
    capacity = remaining / dt

    {sign * min(motor, capacity),
     %{
       "torque" => abs(demand) > w.rated,
       "envelope" => rated > bound,
       "momentum" => motor > capacity
     }}
  end

  defp conserved(rows, model) do
    states =
      for row <- rows do
        w = List.to_tuple(row["body_rate_rad_s"])
        jw = model.j |> Tuple.to_list() |> Enum.map(&Vector3.dot(&1, w)) |> List.to_tuple()
        h = sum_axes(model.wheels, row["wheel_momentum_nms"])
        inertial = Quaternion.rotate(List.to_tuple(row["quaternion"]), Vector3.add(jw, h))
        {inertial, Vector3.dot(jw, w) / 2}
      end

    {initial, energy} = hd(states)

    for {row, {h, e}} <- Enum.zip(rows, states) do
      impulse = Vector3.scale(model.bias_nm, row["epoch_s"])
      expected = Vector3.add(initial, impulse)

      fixed =
        row["wheel_momentum_nms"] == hd(rows)["wheel_momentum_nms"] and
          Vector3.norm(model.bias_nm) == 0

      [
        {:momentum, Vector3.norm(Vector3.subtract(h, expected))},
        {:momentum,
         Vector3.norm(Vector3.subtract(impulse, List.to_tuple(row["impulse_inertial_nms"])))},
        {:energy, if(fixed, do: abs(e - energy), else: 0.0)}
      ]
    end
  end

  defp axial(holds, j, axis, h, mode) do
    {errors, _} =
      Enum.map_reduce(holds, {0.0, 0.0, h}, fn [a, b], {theta, omega, h} ->
        dt = b["epoch_s"] - a["epoch_s"]
        target = if mode == :tie, do: :math.pi(), else: 2 * :math.atan(0.02)

        command =
          if mode == :open,
            do: -0.03,
            else: j * (0.08 * :math.sin((target - theta) / 2) - 0.4 * omega)

        u = max((-0.2 - h) / dt, min((0.2 - h) / dt, max(-0.04, min(0.04, -command))))
        next = theta + dt * omega - u * dt * dt / (2 * j)
        rate = omega - u * dt / j
        q = b["quaternion"]
        angle = 2 * :math.atan2(Enum.at(q, axis + 1), hd(q))

        errors = [
          torque: abs(command - Enum.at(a["command_nm"], axis)),
          angle: abs(next - angle),
          rate: abs(rate - Enum.at(b["body_rate_rad_s"], axis)),
          momentum: abs(h + u * dt - List.last(b["wheel_momentum_nms"]))
        ]

        {errors, {next, rate, h + u * dt}}
      end)

    errors
  end
end
