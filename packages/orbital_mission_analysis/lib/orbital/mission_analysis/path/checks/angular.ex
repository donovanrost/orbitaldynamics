defmodule Orbital.MissionAnalysis.Path.Checks.Angular do
  @moduledoc "Sun, spherical central-body and lunar limb and fixed inertial angular envelopes for a declared body axis."
  @behaviour Orbital.MissionAnalysis.Path.Check
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Foundation.Arguments
  alias Orbital.Astro.Environment.{Moon, Provider}
  alias Orbital.MissionAnalysis.Path.Clearance
  alias Orbital.Foundation.Frame
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.Support, as: S
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.MissionAnalysis.Path.Result

  @impl true
  def id, do: "mission_analysis.path_check.angular"

  @impl true
  def prepare(asset, context, config) do
    S.fields!(
      config,
      ~w(body_axis reference minimum_angle_deg maximum_angle_deg),
      "angular path rule"
    )

    axis = Arguments.unit!(config["body_axis"], "body axis")
    reference = config["reference"]
    kind = reference["kind"]

    direction =
      case kind do
        "inertial" ->
          S.fields!(reference, ~w(kind direction), "inertial reference")
          Arguments.unit!(reference["direction"], "inertial direction")

        k when k in ["sun", "body_limb", "moon_limb"] ->
          S.fields!(reference, ~w(kind), "environment reference")

          unless match?(%SphericalScene{}, context),
            do:
              raise(
                ArgumentError,
                "environment angular rules require an explicit spherical scene"
              )

          if k == "moon_limb" and
               not match?(%Moon{scale: scale} when scale == context.time_scale, context.moon),
             do: raise(ArgumentError, "moon_limb requires a Moon ephemeris attached to the scene")

          nil

        _ ->
          raise ArgumentError, "unknown angular reference"
      end

    low = Arguments.number!(config["minimum_angle_deg"], "minimum_angle_deg", -180, 180)
    high = Arguments.number!(config["maximum_angle_deg"], "maximum_angle_deg", -180, 180)
    if low > high, do: raise(ArgumentError, "angular envelope minimum exceeds maximum")
    first = hd(asset.trajectory.states)

    assumptions = %{
      "configuration" => config,
      "reference_frame" => Atom.to_string(first.frame.name),
      "limits" => [
        "spherical apparent limb, no atmosphere/refraction/terrain",
        "declared body axis and angular thresholds, not spacecraft requirements"
      ]
    }

    assumptions =
      if kind == "moon_limb",
        do: Map.put(assumptions, "moon", Moon.describe(context.moon)),
        else: assumptions

    {:ok, %{axis: axis, kind: kind, direction: direction, scene: context, low: low, high: high},
     assumptions}
  end

  @impl true
  def evaluate(state, pointing, _mode, s) do
    validate_frame!(state, pointing)

    with {:ok, reference, offset} <- reference(state, s) do
      axis = Q.rotate(pointing.quaternion, s.axis)

      angle =
        SphericalScene.degrees(
          :math.atan2(V.norm(V.cross(axis, reference)), V.dot(axis, reference))
        ) - offset

      checks = [
        %CheckResult{
          id: "minimum_angle",
          status:
            if(angle >= s.low) do
              :supported
            else
              :violated
            end,
          margin: angle - s.low,
          margin_unit: "deg"
        },
        %CheckResult{
          id: "maximum_angle",
          status:
            if(angle <= s.high) do
              :supported
            else
              :violated
            end,
          margin: s.high - angle,
          margin_unit: "deg"
        }
      ]

      {:ok, Result.build(checks, %{"angle_deg" => angle, "reference" => s.kind})}
    end
  end

  @impl true
  def phase_check_applies?(%{kind: "inertial"}), do: true

  def phase_check_applies?(%{kind: "sun", scene: scene}),
    do: function_exported?(scene.environment_provider, :sun_direction_rate_bound, 2)

  def phase_check_applies?(_), do: false

  @impl true
  def phase_admission(%{kind: "inertial"}), do: &validate_frame!/2

  def phase_admission(%{kind: "sun", scene: scene}) do
    if Provider.deterministic?(scene) do
      fn state, point ->
        validate_frame!(state, point)
        SphericalScene.validate_state(scene, state)
      end
    end
  end

  def phase_admission(_), do: nil

  defp validate_frame!(state, pointing) do
    unless Frame.compatible?(state.frame, pointing.frame),
      do: raise(ArgumentError, "path orientation frame must match state frame")

    :ok
  end

  # Filter marginal floating-point decisions before substituting an analytic
  # extremum for a sampled angle, including nearly parallel vectors.
  @roundoff_deg 1.0e-9

  @doc "Assess the full fixed-axis phase, or retain sampled coverage when no bound decides the rule."
  @impl true
  def phase_check(session, phase, origin, state_at) do
    a = origin + phase["starts_after_s"]
    b = origin + phase["ends_after_s"]

    with {:ok, ref, drift, metadata} <- phase_reference(session, a, b, state_at),
         {low, high} <-
           Orbital.Attitude.Motion.Cone.extrema(phase, origin, session.axis, ref) do
      # All angles are between 0 and 180. Only the frozen-reference extrema
      # have known attaining witnesses, hence opposite signs for violation tests.
      {outer_low, outer_high, at_min, at_max} =
        Clearance.limits({low, high}, drift, {0, 0}, @roundoff_deg)

      lower = max(0.0, outer_low)
      upper = min(180.0, outer_high)

      status =
        cond do
          lower >= session.low and upper <= session.high ->
            "supported"

          at_min < session.low or at_max > session.high ->
            "violated"

          true ->
            nil
        end

      if status do
        {:continuous, status,
         Map.merge(metadata, %{
           "reference" => session.kind,
           "drift_deg" => drift,
           "roundoff_deg" => @roundoff_deg,
           "frozen_minimum_deg" => low,
           "frozen_maximum_deg" => high,
           "lower_angle_deg" => lower,
           "upper_angle_deg" => upper,
           "minimum_angle_deg" => session.low,
           "maximum_angle_deg" => session.high,
           "minimum_margin_deg" => lower - session.low,
           "maximum_margin_deg" => session.high - upper
         })}
      else
        :sampled
      end
    else
      :unknown -> :sampled
      {:error, _} = error -> error
    end
  end

  defp phase_reference(%{kind: "inertial", direction: ref}, _, _, _), do: {:ok, ref, 0.0, %{}}

  defp phase_reference(%{kind: "sun", scene: scene}, a, b, state_at) do
    provider = scene.environment_provider

    if function_exported?(provider, :sun_direction_rate_bound, 2) do
      mid = a + (b - a) / 2

      with {:ok, rate} when is_number(rate) and rate >= 0 <-
             provider.sun_direction_rate_bound(scene.environment_config, {a, b}),
           {:ok, state} <- state_at.(mid),
           true <- Orbital.Foundation.Epoch.to_seconds(state.epoch) == mid,
           {:ok, env} <- SphericalScene.environment_at(scene, state) do
        {:ok, env.sun_direction, SphericalScene.degrees(rate * max(mid - a, b - mid)),
         %{
           "reference_epoch_s" => mid,
           "rate_bound_rad_s" => rate,
           "reference_direction" => Tuple.to_list(env.sun_direction)
         }}
      else
        false -> :unknown
        :unknown -> :unknown
        {:error, _} = error -> error
        other -> raise ArgumentError, "invalid Sun angular rate bound: #{inspect(other)}"
      end
    else
      :unknown
    end
  end

  defp phase_reference(_, _, _, _), do: :unknown

  # The Sun reference depends only on the epoch (for a deterministic environment
  # provider) once the spacecraft domain is validated, so equal keys share results.
  @impl true
  def shared_result_key(%{kind: "sun", scene: scene} = s, id, state, point) do
    if Provider.deterministic?(scene) and
         Frame.compatible?(point.frame, state.frame) and
         Frame.compatible?(scene.frame, state.frame) and
         state.epoch.scale == scene.time_scale and
         V.norm(state.position_km) > scene.body.equatorial_radius_km do
      {id, s.axis, s.low, s.high, state.epoch, point.quaternion}
    end
  end

  def shared_result_key(_session, _id, _state, _point), do: nil

  @doc false
  def cone_reference(%{kind: "inertial", direction: u}, _, _), do: u

  def cone_reference(s, cells, state_at) do
    fn
      {t, t} ->
        with {:ok, state} <- state_at.(t), {:ok, u, r} <- reference(state, s) do
          {:ok, u, r, r, 0}
        else
          _ -> :unknown
        end

      {a, b} when s.kind == "sun" ->
        case phase_reference(s, a, b, state_at) do
          {:ok, u, d, _} -> {:ok, u, 0, 0, d}
          _ -> :unknown
        end

      {a, b} ->
        Clearance.cone_bound(cells, s, a, b)
    end
  end

  defp reference(_state, %{kind: "inertial"} = s), do: {:ok, s.direction, 0.0}

  defp reference(state, %{kind: "sun"} = s) do
    with {:ok, e} <- SphericalScene.environment_at(s.scene, state),
         do: {:ok, e.sun_direction, 0.0}
  end

  defp reference(state, %{kind: "moon_limb", scene: scene}) do
    with :ok <- SphericalScene.validate_state(scene, state),
         {:ok, u, alpha} <-
           Moon.disc(
             scene.moon,
             Orbital.Foundation.Epoch.to_seconds(state.epoch),
             state.position_km
           ),
         do: {:ok, u, SphericalScene.degrees(alpha)}
  end

  defp reference(state, %{kind: "body_limb", scene: scene}) do
    t = Orbital.Foundation.Epoch.to_seconds(state.epoch)

    with :ok <- SphericalScene.validate_state(scene, state),
         :ok <- admit_epoch(scene, state, t) do
      {:ok, Arguments.unit!(V.scale(state.position_km, -1), "nadir"),
       SphericalScene.degrees(
         :math.asin(scene.body.equatorial_radius_km / V.norm(state.position_km))
       )}
    end
  end

  defp admit_epoch(scene, state, t) do
    if Provider.covers_span?(scene, t, t) do
      :ok
    else
      with {:ok, _} <- SphericalScene.environment_at(scene, state), do: :ok
    end
  end
end
