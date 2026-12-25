defmodule OrbitalWorkbench.Missions.Compiler do
  @moduledoc """
  Compiles a workbench mission document (see `OrbitalWorkbench.Missions`) plus the designs it
  references into library inputs:

    * a `ReferenceMission` manifest (assets, requests, timing) for every fidelity, and
    * for `"detailed"` fidelity, an attitude-aware planning study whose attitude agility,
      operating modes, pointing and resource models come from each design's parts.

  Orbits are circular sun-synchronous, which is what both the manifest and the planner accept.
  """
  alias OrbitalWorkbench.Missions.Conditions
  alias OrbitalWorkbench.Catalog.Planner
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider
  alias Orbital.Astro.Environment.CachedEnvironment

  alias Orbital.Foundation.Quaternion, as: Q

  @deg :math.pi() / 180
  @roll_reference [0, 0, 1]

  @doc "`designs` maps design id to `%{spacecraft: %Spacecraft{}, compiled: compiled | nil}`."
  def compile(doc, designs) do
    with {:ok, assets} <- assets(doc, designs),
         requests = Enum.map(doc["requests"], &request(&1, doc)),
         manifest = manifest(doc, assets, requests),
         {:ok, planning} <- planning(doc, assets, designs) do
      {:ok,
       %{
         "mission" => manifest,
         "design_provenance" =>
           Map.new(
             for a <- assets,
                 a.design.compiled,
                 do: {a.group, Map.take(a.design.compiled, ~w(design conditions evidence))}
           ),
         "planning" => planning,
         "assets" => Enum.map(assets, &%{"id" => &1.id, "design_id" => &1.design_id})
       }}
    end
  end

  # ---------- manifest ----------

  defp manifest(doc, assets, requests) do
    %{
      "mission_id" => doc["mission_id"],
      "epoch_s" => doc["epoch_s"],
      "duration_s" => doc["duration_s"],
      "sample_step_s" => doc["sample_step_s"],
      "max_step_s" => min(doc["sample_step_s"], 10),
      "max_sample_gap_s" => doc["sample_step_s"],
      "solar_year_s" => 31_556_925.216,
      "asset_separation_s" => doc["asset_separation_s"] || 0,
      "assets" => Enum.map(assets, & &1.config),
      "requests" => requests
    }
  end

  defp assets(doc, designs) do
    doc["fleet"]
    |> Enum.reduce_while({:ok, []}, fn group, {:ok, acc} ->
      case designs[group["design_id"]] do
        nil ->
          {:halt, {:error, "Fleet group #{group["id"]} uses a design that no longer exists."}}

        design ->
          conditions = Conditions.for_group(group)

          {design, config} =
            if design.spacecraft.assembly do
              compiled = Planner.run(design.spacecraft.assembly, design.parts, conditions)

              if issue = Enum.find(compiled["issues"], &(&1["severity"] == "error")),
                do:
                  raise(
                    ArgumentError,
                    "#{design.spacecraft.name} #{issue["path"]} #{issue["message"]}"
                  )

              {%{design | compiled: compiled},
               Planner.asset(design.spacecraft.configuration, compiled)}
            else
              {design,
               Map.update!(
                 design.spacecraft.configuration,
                 "payloads",
                 &Conditions.payloads(&1, conditions)
               )}
            end

          count = group["count"] || 1
          spacing = group["spacing_deg"] || min(2, 360 / count)

          units =
            for n <- 1..count do
              id = if count == 1, do: group["id"], else: "#{group["id"]}-#{n}"

              config =
                config
                |> Map.merge(%{
                  "id" => id,
                  "altitude_km" => group["altitude_km"],
                  "local_time_ascending_node_h" => group["ltan_h"],
                  "initial_argument_of_latitude_deg" =>
                    wrap_deg((group["phase_deg"] || 0) + (n - 1) * spacing)
                })

              %{
                id: id,
                group: group["id"],
                design_id: group["design_id"],
                config: config,
                design: design,
                conditions: conditions
              }
            end

          {:cont, {:ok, acc ++ units}}
      end
    end)
  end

  defp request(r, doc) do
    target = Enum.find(doc["targets"], &(&1["id"] == r["target"]))

    %{
      "id" => r["id"],
      "model" => r["model"],
      "activity_type" => r["activity_type"] || r["model"],
      "target" => %{
        "id" => target["id"],
        "latitude_deg" => target["latitude_deg"],
        "longitude_deg" => target["longitude_deg"],
        "altitude_km" => target["altitude_km"] || 0,
        "minimum_elevation_deg" => target["minimum_elevation_deg"] || 10
      },
      "starts_at_s" => r["starts_at_s"],
      # A window can outlast a shortened horizon; nothing past the horizon is planned anyway.
      "ends_at_s" => min(r["ends_at_s"], doc["epoch_s"] + doc["duration_s"]),
      "duration_s" => r["duration_s"],
      "value" => r["value"] || 10,
      "parameters" => r["parameters"],
      "resource_costs" => costs(r["resource_costs"] || %{}, doc["fidelity"])
    }
  end

  # In detailed planning the battery model owns energy, so a fixed per-request energy cost
  # would count it twice (the library rejects the overlap).
  defp costs(costs, "detailed"), do: Map.delete(costs, "energy_wh")
  defp costs(costs, _), do: costs

  # ---------- detailed planning study ----------

  defp planning(%{"fidelity" => "detailed"} = doc, assets, _designs) do
    gaps = for a <- assets, a.design.compiled == nil, uniq: true, do: a.design.spacecraft.name

    with [] <- gaps,
         {:ok, agility} <- agility_all(assets) do
      sun = sun_direction(doc["epoch_s"])
      standby = Map.new(assets, &{&1.id, standby(&1, sun)})

      {:ok,
       %{
         "study_id" => "#{doc["mission_id"]}_planning",
         "mission_manifest" => "compiled",
         "resolution_level" => %{"sample_step_s" => 1, "max_step_s" => 1},
         "refinement" => %{
           "tracking_lookback_s" => 1,
           "time_tolerance_s" => 0.01,
           "max_extra_evaluations" => 512
         },
         "attitude" => %{
           "profile_step_s" => 1,
           "derivative_step_s" => 0.25,
           "search_step_s" => 2,
           "max_candidate_starts" => 128,
           "max_evaluations" => 1_000_000,
           "assets" =>
             Map.new(assets, &{&1.id, attitude(&1, agility[&1.id], doc, standby[&1.id])})
         },
         "path_constraints" => %{
           "sample_steps_s" => path_steps(doc),
           "max_evaluations" => 1_000_000,
           "max_samples_per_segment" => 10_000,
           "assets" => Map.new(assets, &{&1.id, path(&1, doc)})
         },
         "horizon" => %{
           "starts_at_s" => doc["epoch_s"],
           "ends_at_s" => doc["epoch_s"] + doc["duration_s"],
           "time_scale" => "utc",
           "terminals" =>
             Map.new(
               assets,
               &{&1.id,
                %{
                  "strategy" => "fixed_inertial",
                  "frame" => "eci_j2000",
                  "quaternion_wxyz" => standby[&1.id],
                  "mode" => "standby"
                }}
             )
         },
         # Battery charge and node temperature change over minutes; two cadences let the
         # library report whether the answer depends on the step.
         "resources" => %{
           "sample_steps_s" => [10, 5],
           "max_intervals_per_asset" => 5000,
           "max_evaluations" => 1_000_000,
           "assets" => Map.new(assets, &{&1.id, resources(&1)})
         }
       }}
    else
      names when is_list(names) ->
        {:error,
         "Detailed planning needs every design built from parts; #{Enum.join(names, ", ")} is not."}

      {:error, _} = err ->
        err
    end
  end

  defp planning(_doc, _assets, _designs), do: {:ok, nil}

  defp agility_all(assets) do
    Enum.reduce_while(assets, {:ok, %{}}, fn a, {:ok, acc} ->
      case agility(a.design) do
        {:ok, ag} -> {:cont, {:ok, Map.put(acc, a.id, ag)}}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  @doc """
  Whether missions can plan a design at detailed fidelity, as a preview annotation:
  `%{"detailed_planning" => %{"ready" => boolean}}`.
  """
  def detailed_planning(craft, compiled),
    do: %{
      "detailed_planning" => %{
        "ready" => match?({:ok, _}, agility(%{spacecraft: craft, compiled: compiled}))
      }
    }

  @doc """
  Catalog.Intent builds a diagonal tensor from the three principal moments.
  For this diagonal tensor the inverse spectral norm is the reciprocal
  of its smallest moment. Bound total torque and momentum by the sum of ratings,
  leaving directional limits to the wheel model and tracking to the payload.
  """
  def agility(%{spacecraft: craft, compiled: compiled}) do
    wheels =
      Enum.find((compiled || %{})["resource_models"] || [], &(&1["model"] == "reaction_wheels"))

    if wheels do
      c = wheels["configuration"]
      [[x, _, _], [_, y, _], [_, _, z]] = c["inertia_tensor_kg_m2"]
      moment = min(x, min(y, z))
      accel = Enum.sum(c["max_motor_torque_nm"]) / moment
      rate = Enum.sum(c["momentum_capacity_nms"]) / moment

      tracking =
        (compiled["payloads"] || %{})
        |> Map.values()
        |> Enum.map(&(&1["max_tracking_rate_deg_s"] || 1.0e9))
        |> Enum.min(fn -> 1.0e9 end)

      {:ok,
       %{
         "max_accel_deg_s2" => accel / @deg,
         "max_rate_deg_s" => min(rate / @deg, tracking),
         "settling_s" => get_in(craft.assembly, ["bus", "settling_s"]) || 5,
         "wheel_timing_resource_id" => wheels["id"]
       }}
    else
      {:error, "Detailed planning needs #{craft.name} to have a rank-three reaction wheel array."}
    end
  end

  defp attitude(a, agility, doc, standby) do
    Map.merge(agility, %{
      "initial" => %{
        "epoch_s" => doc["epoch_s"],
        "time_scale" => "utc",
        "frame" => "eci_j2000",
        "quaternion_wxyz" => standby,
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      },
      "pointing_configurations" =>
        Map.new(
          Map.keys(a.config["payloads"] || %{}),
          &{&1,
           %{
             "body_to_payload_quaternion" => mount(a),
             "roll_reference_inertial" => @roll_reference
           }}
        )
    })
  end

  # Standby: the mirror faces the sun, so any service attitude (the sun-target bisector) is at
  # most 90 degrees away. The sun moves about a degree a day, so one direction covers the horizon.
  defp sun_direction(epoch_s) do
    {:ok, dataset} = Provider.load(Provider.checked_in_options())
    {:ok, env} = CachedEnvironment.at(Epoch.new!(epoch_s, :utc), dataset)
    unit(env.sun_direction)
  end

  # The same construction the planner uses for tracking (payload +Z along the direction, roll
  # from @roll_reference), so leaving standby costs only the turn toward the target.
  defp standby(a, sun) do
    {:ok, payload_to_inertial} =
      Orbital.Attitude.Alignment.from_direction(
        List.to_tuple(sun),
        List.to_tuple(@roll_reference)
      )

    payload_to_inertial |> Q.multiply(Q.new!(List.to_tuple(mount(a)))) |> Tuple.to_list()
  end

  defp payload_axis(a),
    do: unit(get_in(a.design.spacecraft.assembly || %{}, ["bus", "payload_axis"]) || [0, 0, 1])

  # Body-to-payload rotation: carries the design's payload axis onto the payload frame's +Z.
  defp mount(a) do
    [ax | _] = axis = payload_axis(a)
    d = dot(axis, [0, 0, 1])

    if d < -0.999999 do
      # Opposite: half a revolution about any axis perpendicular to it.
      [0.0 | unit(cross(axis, if(abs(ax) < 0.9, do: [1, 0, 0], else: [0, 1, 0])))]
    else
      unit([1 + d | cross(axis, [0, 0, 1])])
    end
  end

  defp dot(a, b), do: Enum.zip_with(a, b, &(&1 * &2)) |> Enum.sum()

  defp cross([a1, a2, a3], [b1, b2, b3]),
    do: [a2 * b3 - a3 * b2, a3 * b1 - a1 * b3, a1 * b2 - a2 * b1]

  defp unit(v) do
    n = :math.sqrt(dot(v, v))
    Enum.map(v, &(&1 / n))
  end

  defp path(a, doc) do
    bus = (a.design.spacecraft.assembly || %{})["bus"] || %{}
    budgets = a.design.compiled["budgets"]
    standby = a.conditions["base_load_w"] + budgets["steady_load_w"]
    modes = a.conditions
    mirror = a.config["payloads"]["illumination"]

    %{
      "activity_modes" => Map.new(doc["requests"], &{&1["id"], "payload"}),
      "transition_mode" => "maneuver",
      "modes" => %{
        "payload" => mode(modes["payload_w"] || standby, mirror),
        "maneuver" => mode(modes["maneuver_w"] || standby, mirror),
        "standby" => mode(standby, mirror)
      },
      "rules" =>
        if(mirror,
          do: [
            %{
              "id" => "reflected_beam",
              "model" => "reflected_beam",
              "configuration" => %{
                "mirror_normal_body" => bus["payload_axis"] || [0, 0, 1],
                "back_face_behavior" => "two_sided_reflecting_by_assumption",
                "solar_angular_radius_deg" => a.conditions["solar_angular_diameter_deg"] / 2,
                "beam_padding_deg" => 0.02,
                "exclusion_regions" => doc["exclusion_regions"] || []
              }
            }
          ],
          else: []
        )
    }
  end

  # The beam is checked against exclusion regions finely enough to catch a brief sweep across
  # one. With none declared the rule can only answer "supported", so one coarse pass suffices;
  # the path is still walked because the modes on it carry the power and heat loads.
  defp path_steps(doc) do
    if (doc["exclusion_regions"] || []) == [], do: [10], else: [5, 1, 0.25]
  end

  # Every electrical watt is assumed to end up as heat in the thermal node, with no
  # mode-specific radiator; that is conservative for a hot case and recorded as an assumption.
  defp mode(load_w, mirror) do
    params = %{
      "power_load_w" => load_w,
      "thermal_heat_w" => load_w,
      "payload_power_as_heat" => true,
      "thermal_rejection_w_k" => 0
    }

    if mirror, do: Map.put(params, "optical_behavior", "reflecting"), else: params
  end

  defp resources(a), do: a.design.compiled["resource_models"]

  defp wrap_deg(x) do
    w = :math.fmod(x, 360)
    if w < 0, do: w + 360, else: w
  end
end
