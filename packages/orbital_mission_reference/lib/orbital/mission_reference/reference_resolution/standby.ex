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

    with %{terminals: terminals} = h <- policy.horizon,
         %{mode: mode, quaternion: q} = terminal <- terminals[id],
         false <- Map.has_key?(terminal, :boundary),
         nil <- limits[:saved_motion],
         %{"hold_mode" => ^mode, "park_quaternion_wxyz" => park} <- limits[:wait_policy],
         true <- Quaternion.distance_deg(q, park) < 1.0e-9,
         span = {h.start.seconds_since_j2000, h.stop.seconds_since_j2000, q},
         {report, _} <- fixed(refinement, asset, terminal, state_at, cache, span, :proposal) do
      %{path: report, energy: IdleBattery.prepare_route(asset, policy, refinement, cache)}
    else
      _ -> nil
    end
  end

  def certify(refinement, asset, plan, terminal, state_at, cache) do
    with {_, _, _} = span <- stationary_suffix(plan, terminal.mode),
         {%{"method" => "fixed_inertial_enclosure"} = report, {spacing, count}} <-
           fixed(refinement, asset, terminal, state_at, cache, span, :final) do
      Map.merge(report, %{"anchor_step_s" => spacing, "cell_count" => count})
    else
      :domain -> :domain
      nil -> :input
      _ -> :rule
    end
  end

  defp fixed(refinement, asset, terminal, state_at, cache, {start, stop, q}, purpose) do
    lookup = refinement.limb_lookup
    id = asset.id

    with true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
         %{rules: rules, modes: modes} <- cache.path.policy.assets[id],
         %{"optical_behavior" => "blocked_by_assumption"} = params <- modes[terminal.mode],
         {:ok, first} <- state_at.(asset, start),
         true <- Frame.compatible?(first.frame, terminal.frame),
         entries = Enum.map(rules, &{&1.id, cache.path.sessions[{id, &1.id}]}),
         true <- purpose == :proposal or covered_scene?(entries, first, start, stop) do
      at = fn t -> state_at.(asset, t) end
      cells = fn scene -> lookup.(refinement.state_at, scene, {:standby_cells, id}) end
      descriptor = %{"name" => terminal.mode, "parameters" => params}
      {checks, geometry} = bounds(entries, {start, stop, q}, descriptor, first, at, cells)
      covered = geometry != nil and Enum.all?(checks, fn {_, v} -> is_map(v) end)

      report = %{
        "starts_at_s" => start,
        "ends_at_s" => stop,
        "mode" => terminal.mode,
        "quaternion_wxyz" => Tuple.to_list(q),
        "rules" => Map.new(checks),
        "pose_derivation" => Map.get(terminal, :pose_derivation, :null),
        "method" => if(covered, do: "fixed_inertial_enclosure", else: "sample_actual_dwell")
      }

      {report, geometry}
    else
      _ -> nil
    end
  end

  defp covered_scene?(
         [{_, %{session: %{scene: %Orbital.Astro.SphericalScene{} = scene}}} | _] = entries,
         first,
         start,
         stop
       ) do
    Enum.all?(entries, &match?({_, %{session: %{scene: ^scene}}}, &1)) and
      Frame.compatible?(first.frame, scene.frame) and first.epoch.scale == scene.time_scale and
      Orbital.Astro.Environment.Provider.covers_span?(scene, start, stop)
  end

  defp covered_scene?(_, _, _, _), do: false

  # The runner uses a single grid only for unnamed phases. Never extend a
  # certificate through a mode switch or through a saved pointing provider.
  def stationary_suffix(plan, mode) do
    phases =
      Enum.reject(plan["phases"], &(&1["ends_after_s"] <= &1["starts_after_s"])) |> Enum.reverse()

    with [%{"kind" => "hold"} = hold | _] <- phases,
         q = Quaternion.new!(hold["quaternion_wxyz"]),
         [last | _] = suffix <-
           Enum.take_while(phases, fn p ->
             p["kind"] in ["hold", "settle"] and is_nil(p["source_phase"]) and
               Map.get(p, "mode_name", mode) == mode and
               p["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
               p["angular_acceleration_inertial_deg_s2"] == [0, 0, 0] and
               Quaternion.distance_deg(p["quaternion_wxyz"], q) < 1.0e-9
           end),
         start = plan["source_epoch_s"] + List.last(suffix)["starts_after_s"],
         stop = plan["source_epoch_s"] + last["ends_after_s"],
         true <- start < stop and stop == plan["destination_epoch_s"] do
      {start, stop, q}
    else
      _ -> :domain
    end
  end

  defp bounds(entries, {start, stop, q}, descriptor, first, at, cells_for) do
    phase = %{
      "kind" => "hold",
      "starts_after_s" => 0,
      "ends_after_s" => stop - start,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => [0, 0, 0],
      "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
    }

    Enum.map_reduce(entries, nil, fn {id, entry}, geometry ->
      bound =
        case entry do
          %{module: Angular, session: %{kind: "body_limb"} = s} ->
            with {spacing, cells} <- cells_for.(s.scene),
                 %{} = proof <- limb(cells, start, stop, Quaternion.rotate(q, s.axis), s) do
              {proof, spacing, length(cells)}
            else
              _ -> nil
            end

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

      case bound do
        {proof, spacing, count} -> {{id, proof}, {spacing, count}}
        other -> {{id, other || :null}, geometry}
      end
    end)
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
