defmodule Orbital.MissionAnalysis.Attitude.Tracking do
  @moduledoc false
  alias Orbital.Foundation.Vector3
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Attitude.{Law, Derivatives}

  def sample(asset, request, session, t, configuration, policy, state_at, cache) do
    sample_law(
      request.model.pointing_law(session, configuration),
      asset,
      request,
      session,
      t,
      configuration,
      policy,
      state_at,
      cache
    )
  end

  def sample_law(law, asset, request, session, t, configuration, policy, state_at, cache) do
    # Replay and the planner cache bind moving laws through rate only, even
    # for a Sun-only law that could resolve acceleration independently.
    law = if law.order == 2 and is_nil(law.fixed), do: %{law | order: 1}, else: law
    h = policy.derivative_step_s

    fetch = fn epoch, c ->
      resolve(law, asset, request, session, epoch, configuration, policy, state_at, c)
    end

    with {:ok, k, cache} <- Derivatives.sample(law, t, h, true, cache, fetch) do
      q = k.quaternion
      omega = k.angular_velocity_deg_s
      accel = k.angular_acceleration_deg_s2

      point = %{
        "epoch_s" => t,
        "quaternion_wxyz" => Tuple.to_list(q),
        "angular_velocity_inertial_deg_s" => Tuple.to_list(omega),
        "angular_acceleration_inertial_deg_s2" => Tuple.to_list(accel),
        "rate_deg_s" => Vector3.norm(omega),
        "accel_deg_s2" => Vector3.norm(accel)
      }

      point =
        if policy.assets[asset.id][:rigid_body],
          do:
            Map.put(
              point,
              "rigid_body_torque",
              Orbital.Attitude.Motion.RigidBody.at(
                point,
                policy.assets[asset.id].rigid_body
              )
            ),
          else: point

      {:ok, point, cache}
    end
  end

  # Resolve audit facts only after scheduling. Proposal labels and resource
  # workers need kinematics, never a copy of the sampled Earth rotations.
  def evidence(
        %{"pointing_law" => law} = activity,
        asset,
        %{scene: scene, prepared_site: _},
        state_at
      ) do
    mirror = law["primary"] == %{"bisector" => ["sun", "site"]}

    update_in(activity, ["attitude_profile"], fn profile ->
      Enum.map(profile, fn point ->
        {:ok, state} = state_at.(asset, point["epoch_s"])
        {:ok, env} = Orbital.Astro.SphericalScene.environment_at(scene, state)

        point =
          Map.merge(point, %{
            "position_km" => Tuple.to_list(state.position_km),
            "to_fixed" => Enum.map(Tuple.to_list(env.to_fixed), &Tuple.to_list/1)
          })

        if mirror,
          do: Map.put(point, "sun_inertial", Tuple.to_list(env.sun_direction)),
          else: point
      end)
    end)
  end

  def evidence(activity, _, _, _), do: activity

  def specification(request, session, config, h) do
    law = request.model.pointing_law(session, config)

    %{
      "source" => request.id,
      "primary" => direction(law.primary),
      "secondary" => direction(law.secondary),
      "body_to_payload_quaternion" => Tuple.to_list(law.mount),
      "fixed" => if(law.fixed, do: Tuple.to_list(law.fixed), else: :null),
      "rate_method" => if(law.order == 0, do: "fd", else: "analytic"),
      "derivative_step_s" => h
    }
  end

  defp direction({:inertial, v}), do: Tuple.to_list(v)
  defp direction({:bisector, a, b}), do: %{"bisector" => [direction(a), direction(b)]}
  defp direction({kind, id}), do: %{Atom.to_string(kind) => id}
  defp direction(nil), do: :null
  defp direction(d), do: Atom.to_string(d)

  def tracking(
        asset,
        request,
        session,
        start,
        stop,
        configuration,
        policy,
        refinement,
        state_at,
        cache,
        endpoints \\ nil
      ) do
    count = trunc(:math.floor((stop - start) / policy.profile_step_s))

    if count > 10_000 do
      {:unknown, :profile_sample_limit, cache}
    else
      law = request.model.pointing_law(session, configuration)

      times =
        (Enum.map(0..count, &(start + &1 * policy.profile_step_s)) ++ [stop])
        |> Enum.uniq_by(&(&1 * 1.0))
        |> Enum.sort()

      Enum.reduce_while(times, {:ok, [], cache}, fn t, {:ok, points, cache} ->
        sampled =
          case endpoints do
            {first, _} when t === start ->
              {:ok, first, cache}

            {_, last} when t === stop ->
              {:ok, last, cache}

            _ ->
              sample_law(law, asset, request, session, t, configuration, policy, state_at, cache)
          end

        result =
          with {:ok, point, cache} <- sampled,
               {:ok, eligible, cache} <-
                 physical(
                   asset,
                   request,
                   session,
                   t,
                   policy,
                   refinement,
                   state_at,
                   cache,
                   point,
                   law
                 ) do
            limits = policy.assets[asset.id]

            cond do
              not eligible ->
                {:infeasible, {:activity_sample_ineligible, t}, cache}

              point["rate_deg_s"] > limits.max_rate_deg_s ->
                {:infeasible, {:tracking_rate_exceeds_limit, t, point["rate_deg_s"]}, cache}

              point["accel_deg_s2"] > limits.max_accel_deg_s2 ->
                {:infeasible, {:tracking_acceleration_exceeds_limit, t, point["accel_deg_s2"]},
                 cache}

              get_in(point, ["rigid_body_torque", "status"]) == "violated" ->
                {:infeasible, {:tracking_torque_exceeds_limit, t, point["rigid_body_torque"]},
                 cache}

              true ->
                {:ok, point, cache}
            end
          end

        case result do
          {:ok, p, cache} -> {:cont, {:ok, [p | points], cache}}
          other -> {:halt, other}
        end
      end)
      |> case do
        {:ok, points, cache} -> {:ok, Enum.reverse(points), cache}
        other -> other
      end
    end
  end

  def orientation(asset, request, session, t, config, policy, state_at, cache) do
    orientation_law(
      request.model.pointing_law(session, config),
      asset,
      request,
      session,
      t,
      config,
      policy,
      state_at,
      cache
    )
  end

  def orientation_law(law, asset, request, session, t, config, policy, state_at, cache) do
    with {:ok, k, cache} <-
           resolve(law, asset, request, session, t, config, policy, state_at, cache),
         do: {:ok, k.quaternion, cache}
  end

  defp resolve(law, asset, request, session, t, _config, policy, state_at, cache) do
    # A request's law and coverage travel once across replay workers.
    # A different law gets a separate epoch namespace even in the same cache.
    key = {:orientation, asset.id, request.id, :binding}

    {first, last, epoch, cache} =
      case cache.values do
        %{^key => {^law, lo, hi}} ->
          {lo, hi, t * 1.0, cache}

        %{^key => {_, lo, hi}} ->
          {lo, hi, {law, t * 1.0}, cache}

        _ ->
          lo = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)
          hi = Orbital.Foundation.Epoch.to_seconds(List.last(asset.trajectory.states).epoch)
          {lo, hi, t * 1.0, %{cache | values: Map.put(cache.values, key, {law, lo, hi})}}
      end

    if t < first or t > last do
      {:unknown, :profile_derivative_outside_coverage, cache}
    else
      with {:ok, bytes, cache} <-
             cached({:orientation, asset.id, request.id, epoch}, policy, cache, fn ->
               with {:ok, state} <- state_at.(asset, t),
                    {:ok, row} <- Law.resolve(law, state, session),
                    do: {:ok, encode(row)}
             end),
           do: {:ok, decode(bytes), cache}
    end
  end

  defp encode(%{quaternion: {w, x, y, z}, angular_velocity_deg_s: nil}),
    do: <<w::float, x::float, y::float, z::float>>

  defp encode(%{quaternion: {w, x, y, z}, angular_velocity_deg_s: {a, b, c}}),
    do: <<w::float, x::float, y::float, z::float, a::float, b::float, c::float>>

  defp decode(<<w::float, x::float, y::float, z::float, rate::binary>>) do
    velocity =
      case rate do
        <<>> -> nil
        <<a::float, b::float, c::float>> -> {a, b, c}
      end

    %{quaternion: {w, x, y, z}, angular_velocity_deg_s: velocity}
  end

  defp physical(asset, request, session, t, policy, refinement, state_at, cache, point, law) do
    binding = {:orientation, asset.id, request.id, :binding}

    epoch =
      case cache.values do
        %{^binding => {^law, _, _}} -> t * 1.0
        _ -> {law, t * 1.0}
      end

    cached(
      {:physical, asset.id, request.id, epoch},
      policy,
      cache,
      fn ->
        before = t - refinement.tracking_lookback_s
        start = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)

        with {:ok, state} <- state_at.(asset, t),
             {:ok, prior} <- if(before >= start, do: state_at.(asset, before), else: {:ok, nil}) do
          result =
            if function_exported?(request.model, :evaluate_attitude, 4),
              do:
                request.model.evaluate_attitude(
                  state,
                  prior,
                  session,
                  Map.put(
                    point,
                    "body_to_payload_quaternion",
                    policy.assets[asset.id].pointing_configurations[request.model][
                      "body_to_payload_quaternion"
                    ]
                  )
                ),
              else: request.model.evaluate(state, prior, session)

          case result do
            {:ok, %Evaluation{} = e} ->
              {:ok, Evaluation.feasible?(Evaluation.new!(e.checks, e.metrics))}

            {:error, reason} ->
              {:error, reason}

            _ ->
              {:error, :invalid_model_evaluation}
          end
        end
      end
    )
  end

  defp cached(key, policy, cache, evaluate) do
    case Map.fetch(cache.values, key) do
      {:ok, {status, value}} ->
        {status, value, cache}

      :error ->
        if cache.evaluations >= policy.max_evaluations do
          {:error, :attitude_evaluation_budget_exhausted, cache}
        else
          Orbital.MissionAnalysis.Budget.charge!("attitude")
          {status, value} = evaluate.()

          cache = %{
            cache
            | values: Map.put(cache.values, key, {status, value}),
              evaluations: cache.evaluations + 1
          }

          {status, value, cache}
        end
    end
  end
end
