defmodule Orbital.MissionReference.ReferenceResolution.Standby do
  @moduledoc """
  Horizon-wide bounds for a fixed inertial wait. The sampled orbit used to
  design the attitude is never used as evidence of path clearance.
  """
  alias Orbital.Foundation.{Frame, Pointing, Quaternion, Vector3}
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Result}
  alias Orbital.MissionReference.ReferenceResolution.{IdleBattery, RefinedScreen}
  alias Orbital.Reflector.Path.Checks.ReflectedBeam

  @guard_deg 1.0e-7

  def prepare(refinement, asset, policy, state_at, cache) do
    id = asset.id
    limits = policy.assets[id]
    lookup = refinement.limb_lookup

    with %{terminals: terminals} = h <- policy.horizon,
         %{mode: mode, quaternion: q} = terminal <- terminals[id],
         false <- Map.has_key?(terminal, :boundary),
         nil <- limits[:saved_motion],
         %{"hold_mode" => ^mode, "park_quaternion_wxyz" => park} <- limits[:wait_policy],
         true <- Quaternion.distance_deg(q, park) < 1.0e-9,
         true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
         %{rules: rules, modes: modes} <- policy.path_constraints.assets[id],
         %{"optical_behavior" => "blocked_by_assumption"} = params <- modes[mode],
         start = h.start.seconds_since_j2000,
         stop = h.stop.seconds_since_j2000,
         {:ok, first} <- state_at.(asset, start),
         true <- Frame.compatible?(first.frame, terminal.frame) do
      phase = %{
        "kind" => "hold",
        "starts_after_s" => 0,
        "ends_after_s" => stop - start,
        "quaternion_wxyz" => Tuple.to_list(q),
        "angular_velocity_inertial_deg_s" => [0, 0, 0],
        "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
      }

      at = fn t -> state_at.(asset, t) end

      checks =
        for rule <- rules do
          entry = cache.path.sessions[{id, rule.id}]

          bound =
            case entry do
              %{module: Angular, session: %{kind: "body_limb"} = s} ->
                cells = lookup.(refinement.state_at, s.scene, {:standby_cells, id})
                limb(cells, start, stop, Quaternion.rotate(q, s.axis), s)

              %{module: Angular, session: %{kind: "sun"} = s} ->
                with true <- Frame.compatible?(s.scene.frame, first.frame),
                     true <- s.scene.time_scale == first.epoch.scale,
                     {:continuous, "supported", bounds} <-
                       Angular.phase_check(s, phase, start, at),
                     true <-
                       (s.low <= 0 or bounds["minimum_margin_deg"] > @guard_deg) and
                         (s.high >= 180 or bounds["maximum_margin_deg"] > @guard_deg) do
                  bounds
                else
                  _ -> nil
                end

              %{module: ReflectedBeam, session: s} ->
                descriptor = %{"name" => mode, "parameters" => params}

                with {:ok, result} <-
                       ReflectedBeam.evaluate(first, Pointing.new!(first.frame, q), descriptor, s),
                     "supported" <- Result.status(result) do
                  %{"method" => "blocked_by_explicit_assumption"}
                else
                  _ -> nil
                end

              _ ->
                nil
            end

          {rule.id, bound || :null}
        end

      # A successful limb enclosure also authenticates the sampler, scene
      # and complete horizon used by the other two rules.
      covered =
        Enum.all?(checks, fn {_, v} -> is_map(v) end) and
          Enum.any?(checks, fn {_, v} -> v["method"] == "inflated_limb_disc" end)

      report = %{
        "starts_at_s" => start,
        "ends_at_s" => stop,
        "mode" => mode,
        "quaternion_wxyz" => Tuple.to_list(q),
        "rules" => Map.new(checks),
        "pose_derivation" => Map.get(terminal, :pose_derivation, :null),
        "method" => if(covered, do: "fixed_inertial_enclosure", else: "sample_actual_dwell")
      }

      %{path: report, energy: IdleBattery.prepare_route(asset, policy, refinement, cache)}
    else
      _ -> nil
    end
  end

  # If a ray from any enclosed position intersects Earth, the parallel ray
  # from the cell centre must intersect Earth inflated by the cell radius.
  # The inflated disc also bounds positive clearance by angular separation.
  def limb(cells, start, stop, axis, s) do
    radius = s.scene.body.equatorial_radius_km

    cells
    |> Enum.reduce_while({start, 181.0, nil}, fn
      {a, b, _, _}, {t, _, _} = acc when b <= t or a >= stop ->
        {:cont, acc}

      {a, b, c, d}, {t, low, where} when a <= t and is_tuple(c) and d >= 0 ->
        r = Vector3.norm(c)

        if r > radius + d and s.low >= 0 and s.high >= 180 do
          angle = :math.atan2(Vector3.norm(Vector3.cross(axis, c)), -Vector3.dot(axis, c))
          clearance = (angle - :math.asin((radius + d) / r)) * 180 / :math.pi() - @guard_deg

          case clearance do
            x when x <= s.low -> {:halt, nil}
            x when x < low -> {:cont, {min(b, stop), x, [t, min(b, stop)]}}
            _ -> {:cont, {min(b, stop), low, where}}
          end
        else
          {:halt, nil}
        end

      _, _ ->
        {:halt, nil}
    end)
    |> case do
      {through, low, interval} when through == stop ->
        %{
          "method" => "inflated_limb_disc",
          "lower_clearance_deg" => low,
          "limiting_interval_s" => interval,
          "minimum_angle_deg" => s.low
        }

      _ ->
        nil
    end
  end
end
