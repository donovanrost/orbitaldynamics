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

      point =
        Enum.reduce([:primary, :secondary, :sun, :target], point, fn key, acc ->
          case k[key] do
            nil -> acc
            v -> Map.put(acc, Atom.to_string(key) <> "_inertial", Tuple.to_list(v))
          end
        end)

      {:ok, point, cache}
    end
  end

  def specification(request, session, config, h) do
    law = request.model.pointing_law(session, config)

    %{
      "source" => request.id,
      "primary" => direction(law.primary),
      "secondary" => direction(law.secondary),
      "body_to_payload_quaternion" => Tuple.to_list(law.mount),
      "fixed" => if(law.fixed, do: Tuple.to_list(law.fixed), else: :null),
      "rate_method" => Atom.to_string(law.method),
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
               {:ok, {eligible, los}, cache} <-
                 physical(asset, request, session, t, policy, refinement, state_at, cache, point) do
            point = if los, do: Map.put(point, "target_inertial", los), else: point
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
    first = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)
    last = Orbital.Foundation.Epoch.to_seconds(List.last(asset.trajectory.states).epoch)

    if t < first or t > last do
      {:unknown, :profile_derivative_outside_coverage, cache}
    else
      cached({:orientation, asset.id, request.id, {law, t * 1.0}}, policy, cache, fn ->
        with {:ok, state} <- state_at.(asset, t) do
          Law.resolve(law, state, session)
        end
      end)
    end
  end

  defp physical(asset, request, session, t, policy, refinement, state_at, cache, point) do
    cached(
      {:physical, asset.id, request.id, {point["quaternion_wxyz"], t * 1.0}},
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
            # Keep only eligibility and the achieved line of sight for the independent audit.
            {:ok, %Evaluation{} = e} ->
              {:ok,
               {Evaluation.feasible?(Evaluation.new!(e.checks, e.metrics)),
                e.metrics["target_inertial"]}}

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
