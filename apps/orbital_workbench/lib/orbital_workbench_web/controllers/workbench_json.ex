defmodule OrbitalWorkbenchWeb.WorkbenchJSON do
  @moduledoc """
  Browser-facing shapes for saved designs, studies and runs.

  Run results are stored as compact projections of library reports, but they
  still carry evidence the workbench never draws (attitude profiles, window
  evidence). `run/1` keeps only what the client renders, so a completed
  operations run stays a few hundred kilobytes.
  """
  alias OrbitalWorkbench.Workbench.Configuration
  alias OrbitalWorkbench.Catalog
  alias OrbitalWorkbench.Catalog.{Store, Bindings, Cache}

  def workspace(%{spacecraft: spacecraft, studies: studies, runs: runs} = ws) do
    components = ws[:components] || Catalog.components_map()

    %{
      library_version: to_string(Application.spec(:orbital_astro, :vsn)),
      component_kinds: Catalog.describe_kinds(),
      ground_sites: OrbitalWorkbench.GroundSites.list(),
      components:
        components
        |> Map.values()
        |> Enum.sort_by(&{&1.kind, &1.origin != "built_in", &1.name})
        |> Enum.map(&summary(&1, spacecraft)),
      spacecraft: Enum.map(spacecraft, &spacecraft(&1, components)),
      studies: Enum.map(studies, &study/1),
      runs: Enum.map(runs, &run_summary/1)
    }
  end

  def spacecraft(craft, components \\ nil) do
    compiled = craft.assembly && Catalog.compile(craft, components || Catalog.components_map())

    %{
      id: craft.id,
      name: craft.name,
      updated_at: craft.updated_at,
      params: Configuration.spacecraft_params(Catalog.current_asset(craft, compiled)),
      assembly: craft.assembly,
      compiled: compiled,
      # What detailed planning will assume for slews, derived from the wheels and inertia.
      agility:
        case compiled &&
               OrbitalWorkbench.Missions.Compiler.agility(%{
                 spacecraft: craft,
                 compiled: compiled
               }) do
          {:ok, a} -> Map.drop(a, ["rigid_body"])
          _ -> nil
        end
    }
  end

  defp summary(c, designs) do
    used =
      for d <- designs,
          Enum.any?((d.assembly || %{})["parts"] || [], &(&1["component_id"] == c.id)),
          do: %{id: d.id, name: d.name}

    %{
      id: c.id,
      kind: c.kind,
      name: c.name,
      origin: c.origin,
      revision: c.revision,
      manufacturer: c.record["part"]["manufacturer"],
      part_number: c.record["part"]["part_number"],
      values: c.values,
      default_placement: Catalog.Component.placement(c),
      variants: Enum.map(c.bindings, & &1["model"]["variant"]),
      used_by: used
    }
  end

  def component(c) do
    Cache.fetch(:inspector, {c.id, c.sha256}, fn ->
      s = Store.inspect_snapshot(c)
      models = MapSet.new(c.bindings, & &1["model"])

      {:ok, report} =
        Orbital.Components.Fidelity.catalog(
          s,
          Enum.filter(Bindings.declarations(c.kind), &MapSet.member?(models, &1["model"]))
        )

      entry = Enum.find(report["entries"], &(&1["component"]["id"] == c.record["id"]))
      selected = Catalog.selections(c)

      options =
        for d <- Bindings.options(c.record) do
          if selected[d["model"]["variant"]], do: Map.put(d, "status", "bound"), else: d
        end

      %{
        id: c.id,
        name: c.name,
        origin: c.origin,
        record: c.record,
        selections: selected,
        options: options,
        fidelity: entry,
        history: Store.history(c)
      }
    end)
  end

  def study(study) do
    mission = study.configuration["mission"] || %{}
    steps = get_in(study.configuration, ["scenario", "steps"]) || []

    %{
      id: study.id,
      name: study.name,
      kind: study.kind,
      editable: OrbitalWorkbench.Workbench.editable_study?(study),
      document: study.configuration["document"],
      inserted_at: study.inserted_at,
      updated_at: study.updated_at,
      params:
        if(OrbitalWorkbench.Workbench.editable_study?(study),
          do: Configuration.study_params(study.configuration)
        ),
      summary: %{
        mission_id: mission["mission_id"],
        epoch_s: mission["epoch_s"],
        duration_s: mission["duration_s"],
        asset_count: length(mission["assets"] || []),
        request_count: length(mission["requests"] || []),
        step_count: length(steps),
        spacecraft_design: study.configuration["spacecraft_design"]
      }
    }
  end

  def run_summary(run) do
    %{
      id: run.id,
      study_id: run.study_id,
      name: run.name,
      kind: run.kind,
      status: run.status,
      phase: run.phase,
      error: run.error,
      elapsed_ms: run.elapsed_ms,
      inserted_at: run.inserted_at
    }
  end

  # Inputs that are bookkeeping, not part of what the run computed from.
  @volatile_inputs ~w(captured_at library_version workbench_version)

  @doc """
  A study's runs for the history view: when, outcome, the captured inputs in brief, and which
  inputs changed from the run before it.
  """
  def run_history(rows) do
    rows
    |> Enum.reverse()
    |> Enum.map_reduce(nil, fn row, previous ->
      inputs = row.run.inputs || %{}
      {history_entry(row, inputs, previous), inputs}
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp history_entry(row, inputs, previous) do
    mission = inputs["mission"] || %{}

    row.run
    |> Map.delete(:inputs)
    |> run_summary()
    |> Map.merge(%{
      library_version: row.library_version || inputs["library_version"],
      captured_at: inputs["captured_at"],
      stage_count: row.stage_count || 0,
      initial_scheduled: row.initial_scheduled,
      completed_services: row.completed_services,
      inputs: %{
        asset_count: length(mission["assets"] || []),
        request_count: length(mission["requests"] || []),
        duration_s: mission["duration_s"],
        step_count: length(get_in(inputs, ["scenario", "steps"]) || []),
        spacecraft_design: get_in(inputs, ["spacecraft_design", "name"])
      },
      changed: previous && changed_inputs(previous, inputs)
    })
  end

  # Names the parts of the inputs that differ, one level into the mission.
  defp changed_inputs(before, now) do
    {b_mission, b_rest} = Map.pop(Map.drop(before, @volatile_inputs), "mission", %{})
    {n_mission, n_rest} = Map.pop(Map.drop(now, @volatile_inputs), "mission", %{})

    differing = fn a, b ->
      (Map.keys(a) ++ Map.keys(b)) |> Enum.uniq() |> Enum.filter(&(a[&1] != b[&1]))
    end

    Enum.sort(differing.(b_mission || %{}, n_mission || %{}) ++ differing.(b_rest, n_rest))
  end

  def run(run) do
    inputs = run.inputs || %{}
    mission = inputs["mission"] || %{}
    result = run.result || %{}

    run
    |> run_summary()
    |> Map.merge(%{
      library_version: result["library_version"] || inputs["library_version"],
      captured_at: inputs["captured_at"],
      epoch_s: mission["epoch_s"],
      duration_s: mission["duration_s"],
      mission:
        Map.take(
          mission,
          ~w(mission_id max_step_s max_sample_gap_s sample_step_s asset_separation_s)
        ),
      spacecraft_design: inputs["spacecraft_design"],
      # Mission runs capture the authored document they compiled from, so the editor can say
      # what has changed since.
      document: inputs["document"],
      stations: inputs["stations"] || [],
      assets: Enum.map(mission["assets"] || [], &asset/1),
      requests: Enum.map(mission["requests"] || [], &request/1),
      steps: Enum.map(get_in(inputs, ["scenario", "steps"]) || [], &step/1),
      tracks: Enum.map(result["tracks"] || [], &track/1),
      stages: Enum.map(result["stages"] || [], &stage/1),
      operations: operations(result["operations"]),
      # Runs from before events existed have neither key.
      event_types: get_in(result, ["events", "types"]) || [],
      events: get_in(result, ["events", "events"]) || [],
      commanding: result["commanding"]
    })
  end

  defp asset(a) do
    payload = get_in(a, ["payloads", "illumination"]) || %{}

    %{
      id: a["id"],
      altitude_km: a["altitude_km"],
      dry_mass_kg: a["dry_mass_kg"],
      initial_argument_of_latitude_deg: a["initial_argument_of_latitude_deg"],
      local_time_ascending_node_h: a["local_time_ascending_node_h"],
      mirror_area_m2: payload["mirror_area_m2"],
      mirror_max_dimension_m: payload["mirror_max_dimension_m"],
      reflectivity: payload["reflectivity"],
      max_tracking_rate_deg_s: payload["max_tracking_rate_deg_s"],
      max_mirror_incidence_deg: payload["max_mirror_incidence_deg"],
      budgets: a["resource_budgets"] || %{}
    }
  end

  defp request(r) do
    target = r["target"] || %{}
    params = r["parameters"] || %{}

    %{
      id: r["id"],
      target: target["id"],
      lat: target["latitude_deg"],
      lon: target["longitude_deg"],
      start: r["starts_at_s"],
      end: r["ends_at_s"],
      duration: r["duration_s"],
      value: r["value"],
      min_el: params["minimum_elevation_deg"] || target["minimum_elevation_deg"],
      max_sun_el: params["maximum_target_sun_elevation_deg"],
      min_irr: params["site_service"]["target"]["value"],
      radius_km: params["site_service"]["region"]["radius_km"]
    }
  end

  defp step(s) do
    scheduling = s["scheduling"] || get_in(s, ["change", "scheduling"]) || %{}

    %{
      id: s["id"],
      kind: s["kind"],
      as_of: s["as_of_s"],
      outages:
        Enum.map(get_in(scheduling, ["availability", "outages"]) || [], fn o ->
          %{
            id: o["id"],
            asset: o["asset_id"],
            start: o["starts_at_s"],
            end: o["ends_at_s"],
            scope: get_in(o, ["scope", "ids"]) || []
          }
        end)
    }
  end

  defp track(t) do
    %{
      id: t["id"],
      p:
        Enum.map(t["points"] || [], fn p ->
          [p["t"], round4(p["lon"]), round4(p["lat"]), round4(p["sun_lon"]), round4(p["sun_lat"])]
        end)
    }
  end

  defp stage(s) do
    %{
      name: s["name"],
      status: s["planning_status"],
      budgets: s["budgets"] || %{},
      limits: s["limits"] || [],
      activities:
        Enum.map(s["activities"] || [], fn a ->
          %{
            asset: a["asset_id"],
            req: a["request_id"],
            start: a["starts_at_s"],
            end: a["ends_at_s"],
            value: a["value"]
          }
        end),
      requests:
        Enum.map(s["requests"] || [], fn r ->
          %{
            id: r["request_id"],
            status: r["status"],
            reasons: r["reasons"] || [],
            opps: r["opportunity_count"],
            duration: r["required_duration_s"]
          }
        end),
      opps:
        Enum.map(s["opportunities"] || [], fn o ->
          %{
            asset: o["asset_id"],
            req: o["request_id"],
            start: o["starts_at_s"],
            end: o["ends_at_s"]
          }
        end),
      analyses:
        Enum.map(s["analyses"] || [], fn a ->
          %{
            asset: a["asset_id"],
            req: a["request_id"],
            status: a["status"],
            failed: a["failed_check_counts"] || %{},
            ok: a["feasible_sample_count"] || 0,
            n: a["evaluated_sample_count"] || 0,
            # Runs from before per-sample checks were kept have none; the client copes.
            checks: a["checks"] || [],
            cmd: a["command"],
            s:
              Enum.map(a["samples"] || [], fn x ->
                [
                  x["t"],
                  if(x["feasible"], do: 1, else: 0),
                  x["irradiance"],
                  x["elevation"],
                  x["failed_mask"] || 0,
                  x["near"]
                ]
              end)
          }
        end),
      resources:
        Enum.map(s["resources"] || [], fn r ->
          %{
            asset: r["asset_id"],
            reserve: r["reserve_wh"],
            p: Enum.map(r["points"] || [], &[&1["t"], &1["value"]])
          }
        end)
    }
  end

  defp operations(nil), do: nil

  defp operations(ops) do
    %{
      verification: ops["verification_status"],
      run_status: ops["run_status"],
      execution: ops["execution_summary"] || %{},
      closed:
        Enum.map(
          get_in(ops, ["final_accepted_execution_history", "closed_requests"]) || [],
          fn c ->
            %{
              id: get_in(c, ["request", "id"]),
              status: c["status"],
              asset: get_in(c, ["baseline_activity", "asset_id"]),
              reported_at: c["reported_at_s"]
            }
          end
        )
    }
  end

  defp round4(v) when is_float(v), do: Float.round(v, 4)
  defp round4(v), do: v
end
