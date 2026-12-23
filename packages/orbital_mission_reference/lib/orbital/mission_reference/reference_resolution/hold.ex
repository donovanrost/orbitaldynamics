defmodule Orbital.MissionReference.ReferenceResolution.Hold do
  @moduledoc false
  @behaviour Orbital.MissionAnalysis.Path.Batch
  alias Orbital.Astro.Environment.Provider
  alias Orbital.Foundation.{Frame, Pointing, Quaternion, Vector3}
  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Clearance, Result}
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.MissionAnalysis.Native

  @row 56

  # Only uniform original anchors are admitted. These bounds ensure every
  # intermediate RK4 position is nonzero and all velocity and position
  # components are comfortably inside the scalar validation limits.
  def pack(anchors, step, model) when step >= 5 and step <= 60 and step == trunc(step) do
    with <<first::float-native, _::binary>> = rows when byte_size(rows) >= 112 <- rows(anchors),
         true <- valid?(rows, first, 0, step) do
      {first, step, rows, model}
    else
      _ -> nil
    end
  end

  def pack(_, _, _), do: nil

  defp rows(rows) when is_binary(rows), do: rows

  defp rows(states) do
    Enum.reduce_while(states, <<>>, fn state, rows ->
      if state.epoch.scale == :utc and
           Frame.compatible?(state.frame, Frame.earth_inertial_j2000()) do
        {:cont,
         <<rows::binary,
           Orbital.Astro.Trajectory.Rows.pack(
             state,
             Orbital.Foundation.Epoch.to_seconds(state.epoch)
           )::binary>>}
      else
        {:halt, nil}
      end
    end)
  end

  defp valid?(<<>>, _, _, _), do: true

  defp valid?(
         <<t::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
           v::float-native, w::float-native, tail::binary>>,
         first,
         n,
         step
       ) do
    radius = Vector3.norm({x, y, z})

    t == first + n * step and radius >= 6000 and radius <= 100_000 and
      Vector3.norm({u, v, w}) < 20 and valid?(tail, first, n + 1, step)
  end

  defp valid?(_, _, _, _), do: false

  @impl true
  def prepare(refinement, asset, mode, cache, a, b) do
    lookup = refinement.path_state
    phase = cache.path_section
    checks = cache.phase_checks

    rules =
      for rule <- cache.path.policy.assets[asset.id].rules do
        entry = cache.path.sessions[{asset.id, rule.id}]

        proof =
          case entry do
            %{module: Angular, session: %{kind: "moon_limb"} = s} ->
              with cells when is_binary(cells) <-
                     RefinedScreen.position_cells(refinement, asset, s.scene),
                   axis = Quaternion.rotate(Motion.phase_at(phase, 0.0).quaternion, s.axis),
                   %{} <- Clearance.hold(cells, a, b, axis, s) do
                %{"status" => "supported"}
              else
                _ -> nil
              end

            _ ->
              checks.entries[{phase, rule.id}]
          end

        {entry.module, entry.session, proof}
      end

    limbs = for {Angular, %{kind: "body_limb"} = s, _} <- rules, do: s

    with [limb] <- limbs,
         scene = limb.scene,
         {angular, extra} = Enum.split_with(rules, &(elem(&1, 0) == Angular)),
         true <- Enum.all?(angular, &eligible?(&1, scene)),
         behavior when is_integer(behavior) <- verdict(extra, scene, mode),
         true <- Provider.covers_span?(scene, a, b),
         true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
         {first, spacing, rows, model} <-
           lookup.(refinement.state_at, scene, {:path_anchors, asset.id}),
         true <- a >= first and b <= first + (div(byte_size(rows), @row) - 1) * spacing do
      point = Pointing.new!(scene.frame, Motion.phase_at(phase, 0.0).quaternion)
      axis = Quaternion.rotate(point.quaternion, limb.axis)
      params = Native.parameters(scene.body, axis, limb.low, limb.high, model)

      prepared = %{
        first: first,
        spacing: spacing,
        rows: rows,
        params: params,
        model: model,
        verdict: behavior,
        point: point,
        rules: rules,
        state_at: checks.state_at,
        asset: asset,
        mode: mode,
        stage: cache.path_stage
      }

      ids =
        for {rule, {_, _, nil}} <- Enum.zip(cache.path.policy.assets[asset.id].rules, rules),
            do: rule.id

      {:ok, prepared, ids}
    else
      _ -> :scalar
    end
  end

  defp eligible?({Angular, %{kind: "body_limb", scene: scene}, nil}, scene), do: true

  defp eligible?({Angular, %{kind: kind, scene: scene}, %{"status" => "supported"}}, scene)
       when kind in ["sun", "moon_limb"],
       do: true

  defp eligible?({Angular, %{kind: "inertial"}, %{"status" => "supported"}}, _), do: true
  defp eligible?(_, _), do: false

  defp verdict([], _, _), do: 0

  defp verdict([{module, session, nil}], scene, mode) do
    if function_exported?(module, :hold_verdict, 3) do
      case module.hold_verdict(session, scene, mode) do
        :proved -> 1
        :unknown -> 2
        _ -> nil
      end
    end
  end

  defp verdict(_, _, _), do: nil

  @impl true
  def check(data, :native, start, step, count, skip) do
    i = floor((start - data.first) / data.spacing)
    j = floor((start + (count - 1) * step - data.first) / data.spacing)
    j = if data.model == :cubic, do: min(j + 1, div(byte_size(data.rows), @row) - 1), else: j
    anchors = binary_part(data.rows, i * @row, (j - i + 1) * @row)

    case Native.check(anchors, data.params, start, step, count, data.verdict, skip) do
      {^count, _} ->
        :supported

      {index, code} ->
        if code == 2, do: Budget.count_stage(data.stage <> "_ambiguous")
        {:issue, index}
    end
  end

  # Adjudication builds complete evidence. Here all unproved decisions at
  # the flagged tick must be attempted, regardless of their order.
  def check(data, :reference, start, step, count, {offset, stride}) do
    Enum.reduce_while(0..(count - 1), :supported, fn i, _ ->
      if stride > 0 and rem(i, stride) == offset do
        {:cont, :supported}
      else
        with {:ok, state} <- data.state_at.(data.asset, start + i * step),
             true <-
               Enum.reduce(data.rules, true, fn rule, ok ->
                 supported?(rule, state, data.point, data.mode) and ok
               end) do
          {:cont, :supported}
        else
          _ -> {:halt, {:issue, i}}
        end
      end
    end)
  end

  defp supported?({module, session, nil}, state, point, mode) do
    case module.evaluate(state, point, mode, session) do
      {:ok, result} ->
        Result.status(result) == "supported" and
          (module != Angular or Enum.all?(result.checks, &(abs(&1.margin) > 1.0e-10)))

      _ ->
        false
    end
  end

  defp supported?({Angular, %{kind: "moon_limb", scene: scene}, _}, state, _point, _mode),
    do: Orbital.Astro.SphericalScene.validate_state(scene, state) == :ok

  defp supported?({Angular, session, _}, state, point, _mode),
    do: Angular.phase_admission(session).(state, point) == :ok
end
