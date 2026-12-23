defmodule Orbital.MissionReference.ConstellationScaling do
  @moduledoc "Reference fleet-day design inputs and the separate short clustered contention benchmark."
  alias Orbital.MissionReference.{ReferenceMission, ConstellationBenchmark}
  alias Orbital.MissionReference.PlanRevision.Snapshot

  @doc "Short clustered contention fixture. Six members reproduce the original reference study."
  def clustered_inputs!(size, demand \\ 9) do
    unless is_integer(size) and size in 6..100 and is_integer(demand) and demand in 1..100,
      do: raise(ArgumentError, "scaling requires 6..100 spacecraft and 1..100 requests")

    build_inputs(size, demand, nil, 1)
  end

  @doc "Build a nested fleet from a named design or a JSON-decoded design map."
  def fleet_inputs!(design, size, sites \\ 25, requests_per_site \\ 1)
      when (is_map(design) or design in ["illumination", "mixed"]) and is_integer(size) and
             size in 1..6000 and is_integer(sites) and sites in 1..2000 and
             is_integer(requests_per_site) and requests_per_site in 1..100 do
    build_inputs(size, sites * requests_per_site, design, requests_per_site)
  end

  def fleet_day_inputs!(design, size, sites, requests_per_site \\ 1, availability \\ "twilight")
      when availability in ["all-day", "twilight", "twilight-wide"] and
             (is_map(design) or design in ["mixed", "illumination"]) and is_integer(size) and
             size in 1..6000 and is_integer(sites) and sites in 1..2000 and
             is_integer(requests_per_site) and requests_per_site in 1..100 do
    alias Orbital.Foundation.Vector3

    {mission, study} =
      build_inputs(size, sites * requests_per_site, design, requests_per_site, availability)

    sun = List.to_tuple(mission["constellation"]["sun_direction"])
    delta = 86_400 - mission["duration_s"]

    mission = Map.put(mission, "duration_s", 86_400)

    study =
      study
      |> update_in(["horizon", "ends_at_s"], &(&1 + delta))
      |> put_in(["attitude", "max_evaluations"], 100_000_000)
      |> put_in(["path_constraints", "max_samples_per_segment"], 350_000)
      |> put_in(["resources", "max_intervals_per_asset"], 200_000)
      |> put_in(["resources", "max_evaluations"], 100_000_000)

    study =
      Enum.reduce(mission["assets"], study, fn asset, acc ->
        id = asset["id"]
        r = List.to_tuple(asset["initial_state"]["position_km"])
        v = List.to_tuple(asset["initial_state"]["velocity_km_s"])
        {hx, hy, _} = Vector3.cross(r, v)

        {park, derivation} = idle_pose(asset, acc, mission, sun, {-hy, hx, 0.0})
        park = Tuple.to_list(park)

        wait = %{
          "hold_mode" => "standby",
          "switch_mode" => "maneuver",
          "initial_mode" => "standby",
          "entry_s" => 5,
          "exit_s" => 5,
          "minimum_dwell_s" => 60,
          "park_minimum_dwell_s" => 60,
          "park_quaternion_wxyz" => park
        }

        acc
        |> put_in(["attitude", "assets", id, "wait_policy"], wait)
        |> put_in(["horizon", "terminals", id, "pose_derivation"], derivation)
        |> put_in(["attitude", "assets", id, "initial", "quaternion_wxyz"], park)
        |> put_in(["horizon", "terminals", id, "quaternion_wxyz"], park)
        |> put_in(
          ["path_constraints", "assets", id, "modes", "standby", "optical_behavior"],
          "blocked_by_assumption"
        )
      end)

    assets =
      Enum.map(mission["assets"], &put_in(&1, ["resource_budgets", "observation_tokens"], 48))

    {%{mission | "assets" => assets}, study}
  end

  defp idle_pose(asset, study, mission, sun, roll) do
    alias Orbital.Astro.Propagators.J2
    alias Orbital.Foundation.{Arguments, CentralBody, Epoch, Frame, StateVector, Vector3}
    alias Orbital.MissionAnalysis.Attitude.IdlePose
    id = asset["id"]
    body = CentralBody.earth()

    first =
      StateVector.new!(
        List.to_tuple(asset["initial_state"]["position_km"]),
        List.to_tuple(asset["initial_state"]["velocity_km_s"]),
        Epoch.new!(mission["epoch_s"], :utc),
        Frame.earth_inertial_j2000()
      )

    states =
      Stream.iterate(first, fn state ->
        {:ok, next} = J2.coast(state, body, 120, 30)
        next
      end)
      |> Stream.take(721)

    rules = study["path_constraints"]["assets"][id]["rules"]
    battery = Enum.find(study["resources"]["assets"][id], &(&1["model"] == "battery"))

    axis =
      case get_in(battery, ["configuration", "generation", "panels"]) do
        [%{"normal_body" => axis}] ->
          Arguments.unit!(axis, "idle panel normal")

        _ ->
          raise ArgumentError,
                "fleet-day idle attitude requires one body-mounted solar panel for #{id}"
      end

    limb =
      rules
      |> Enum.filter(fn rule ->
        c = rule["configuration"]

        rule["model"] == "angular" and c["reference"]["kind"] == "body_limb" and
          Vector3.norm(
            Vector3.subtract(
              Arguments.unit!(c["body_axis"], "limb axis"),
              axis
            )
          ) <= 1.0e-12
      end)
      |> Enum.max_by(& &1["configuration"]["minimum_angle_deg"], fn ->
        raise ArgumentError,
              "fleet-day idle attitude requires a body-limb angular rule on the panel axis for #{id}"
      end)

    {pose, evidence} =
      IdlePose.resolve!(
        states,
        body.equatorial_radius_km,
        sun,
        axis,
        {0, 0, 1},
        roll,
        limb["configuration"]["minimum_angle_deg"],
        1.0
      )

    {pose,
     Map.merge(evidence, %{
       "reference_epoch_s" => mission["epoch_s"],
       "sample_step_s" => 120,
       "integration_step_s" => 30,
       "design_rule_id" => limb["id"],
       "replay_rule_ids" => Enum.map(rules, & &1["id"])
     })}
  end

  defp build_inputs(size, demand, design, requests_per_site, availability \\ nil) do
    distinct? = design != nil

    m =
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/small_constellation.json")
      )

    s =
      ReferenceMission.load!(
        Application.app_dir(
          :orbital_mission_reference,
          "priv/studies/small_constellation_planning.json"
        )
      )

    requests =
      for i <- 0..(demand - 1) do
        q =
          if distinct? do
            base = hd(m["requests"])

            site = div(i, requests_per_site)

            target = %{
              base["target"]
              | "id" => "site-#{site}",
                "latitude_deg" => rem(site * 37, 141) - 70,
                "longitude_deg" => rem(site * 137, 360) - 180
            }

            %{base | "target" => target}
          else
            Enum.at(m["requests"], rem(i, 9))
          end

        Map.put(q, "id", if(i < 9 and not distinct?, do: q["id"], else: "request-#{i + 1}"))
      end

    {indexed, distribution} =
      case availability do
        nil ->
          {Enum.with_index(requests), nil}

        "all-day" ->
          delta = 86_400 - m["duration_s"]

          {Enum.with_index(requests, fn q, i ->
             {Map.update!(q, "ends_at_s", &(&1 + delta)), i}
           end), %{"rule" => "all-day"}}

        twilight ->
          width = if twilight == "twilight", do: 1, else: 2
          __MODULE__.Demand.windows(requests, m["epoch_s"], requests_per_site, width)
      end

    requests = Enum.map(indexed, &elem(&1, 0))
    m = if distribution, do: Map.put(m, "demand_distribution", distribution), else: m

    {assets, m} =
      if distinct? do
        {members, provenance} = expand!(design, size, m)

        assets =
          Enum.with_index(members, fn member, i ->
            Enum.at(m["assets"], rem(i, 6))
            |> Map.drop(
              ~w(altitude_km local_time_ascending_node_h initial_argument_of_latitude_deg)
            )
            |> Map.put("id", "demo-#{i + 1}")
            |> Map.put("initial_state", member["initial_state"])
          end)

        {assets, Map.put(m, "constellation", provenance)}
      else
        assets =
          for i <- 0..(size - 1) do
            a = Enum.at(m["assets"], rem(i, 6))
            group = div(i, 6)
            angle = a["initial_argument_of_latitude_deg"] + 0.25 * group

            %{
              a
              | "id" => "demo-#{i + 1}",
                "initial_argument_of_latitude_deg" => angle - 360 * :math.floor(angle / 360),
                "local_time_ascending_node_h" => a["local_time_ascending_node_h"] + 0.01 * group
            }
          end

        {assets, m}
      end

    s =
      Enum.reduce(
        [
          ["attitude", "assets"],
          ["path_constraints", "assets"],
          ["resources", "assets"],
          ["horizon", "terminals"]
        ],
        s,
        fn path, s ->
          original = get_in(s, path)

          templates =
            if path == ["path_constraints", "assets"] do
              Map.new(original, fn {id, template} ->
                modes =
                  indexed
                  |> Map.new(fn {q, j} ->
                    original_request = Enum.at(m["requests"], rem(j, 9))
                    {q["id"], template["activity_modes"][original_request["id"]]}
                  end)

                {id, Map.put(template, "activity_modes", modes)}
              end)
            else
              original
            end

          entries =
            assets
            |> Enum.with_index()
            |> Map.new(fn {asset, i} -> {asset["id"], templates["demo-#{rem(i, 6) + 1}"]} end)

          put_in(s, path, entries)
        end
      )

    s =
      s
      |> put_in(["attitude", "max_evaluations"], 1_000_000)
      |> put_in(["path_constraints", "max_evaluations"], 1_000_000)
      |> put_in(["resources", "max_evaluations"], 1_000_000)

    mission = m |> Map.put("assets", assets) |> Map.put("requests", requests)

    if requests_per_site == 1 do
      {mission, s}
    else
      sites = requests |> Enum.map(& &1["target"]) |> Enum.uniq_by(& &1["id"])

      references =
        indexed
        |> Enum.map(fn {r, index} ->
          offset =
            if availability in ["twilight", "twilight-wide"],
              do: 0,
              else: rem(index, requests_per_site)

          r
          |> Map.put("site_id", r["target"]["id"])
          |> Map.delete("target")
          |> Map.update!("starts_at_s", &(&1 + offset))
        end)

      {mission |> Map.put("sites", sites) |> Map.put("requests", references), s}
    end
  end

  defp expand!(name, size, m) when name in ["illumination", "mixed"] do
    design =
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/constellations/#{name}.json")
      )

    expand!(design, size, m)
  end

  defp expand!(design, size, mission) when is_map(design),
    do: Orbital.MissionReference.Design.Constellation.expand!(design, size, mission)

  def run_case!(size, demand, opts) do
    unless Keyword.keyword?(opts), do: raise(ArgumentError, "scaling controls must be keywords")
    opts = Keyword.put_new(opts, :full_diagnostics, false)

    unless Keyword.keyword?(opts) and
             Enum.sort(Keyword.keys(opts)) ==
               ~w(full_diagnostics max_memory_bytes profile timeout_ms)a,
           do: raise(ArgumentError, "explicit memory/time/profile controls required")

    budget = opts[:max_memory_bytes]
    timeout = opts[:timeout_ms]
    profile = opts[:profile]

    unless is_integer(budget) and budget in 16_000_000..8_000_000_000 and is_integer(timeout) and
             timeout in 1000..1_800_000 and is_boolean(profile) and
             is_boolean(opts[:full_diagnostics]),
           do: raise(ArgumentError, "invalid scaling resource controls")

    {mission, study} = clustered_inputs!(size, demand)

    task =
      Task.async(fn ->
        :erlang.garbage_collect()
        started = System.monotonic_time(:millisecond)

        try do
          {summary, report} =
            ConstellationBenchmark.run_case!(mission, study, size,
              include_samples: opts[:full_diagnostics]
            )

          # Full physical/evidence computation remains enabled. Large scaling runs
          # save a compact deterministic projection, not serialized diagnostic trees.
          digest = Snapshot.digest(Map.delete(summary, "timings"))

          %{
            status: "completed",
            path_rule_evaluation_count:
              get_in(report, ["attitude_planning", "path_constraints", "rule_evaluation_count"]) ||
                :null,
            summary:
              Map.merge(summary, %{
                "summary_sha256" => digest,
                "wall_ms" => System.monotonic_time(:millisecond) - started,
                "opportunity_search_status_counts" =>
                  Enum.frequencies_by(
                    report["analyses"],
                    &get_in(&1, ["opportunity_evidence", "status"])
                  )
              })
          }
        rescue
          e -> %{status: "failed", error: Exception.message(e)}
        catch
          kind, reason -> %{status: "failed", error: "#{kind}: #{inspect(reason)}"}
        end
      end)

    started = System.monotonic_time(:millisecond)

    initial = %{
      samples: 0,
      top: %{},
      inclusive: %{},
      modules: %{},
      peak: 0,
      last_memory: started - 1000
    }

    monitor(task, started, budget, timeout, profile, initial)
    |> Map.merge(%{
      "asset_count" => size,
      "request_count" => demand,
      "observed_wall_ms" => System.monotonic_time(:millisecond) - started,
      "input_sha256" => Snapshot.digest(%{"mission" => mission, "study" => study}),
      "controls" => Map.new(opts),
      "report_retention" =>
        "compact saved summary; all model/path/resource checks computed; dense opportunity diagnostics retained across pairs only with full_diagnostics=true"
    })
  end

  defp monitor(task, start, budget, timeout, profile, acc) do
    now = System.monotonic_time(:millisecond)
    memory? = now - acc.last_memory >= 1000
    total = if memory?, do: :erlang.memory(:total), else: acc.peak
    acc = if memory?, do: %{acc | peak: max(total, acc.peak), last_memory: now}, else: acc
    acc = if profile, do: sample(task.pid, acc), else: acc

    cond do
      total > budget ->
        Task.shutdown(task, :brutal_kill)

        finish(
          %{
            status: "memory_budget_exceeded",
            error: "sampled VM memory exceeded declared ceiling"
          },
          acc
        )

      now - start > timeout ->
        Task.shutdown(task, :brutal_kill)
        finish(%{status: "timeout", error: "declared runtime ceiling exceeded"}, acc)

      true ->
        case Task.yield(task, if(profile, do: 20, else: 100)) do
          {:ok, value} -> finish(value, acc)
          {:exit, reason} -> finish(%{status: "failed", error: inspect(reason)}, acc)
          nil -> monitor(task, start, budget, timeout, profile, acc)
        end
    end
  end

  defp sample(pid, acc) do
    case Process.info(pid, :current_stacktrace) do
      {:current_stacktrace, frames} ->
        keys =
          Enum.map(frames, fn {m, f, a, _} ->
            "#{inspect(m)}.#{f}/#{if(is_list(a), do: length(a), else: a)}"
          end)

        top = if keys == [], do: acc.top, else: Map.update(acc.top, hd(keys), 1, &(&1 + 1))

        inclusive =
          Enum.reduce(Enum.uniq(keys), acc.inclusive, fn k, m ->
            Map.update(m, k, 1, &(&1 + 1))
          end)

        modules =
          frames
          |> Enum.map(fn {m, _, _, _} -> inspect(m) end)
          |> Enum.uniq()
          |> Enum.reduce(acc.modules, fn m, counts -> Map.update(counts, m, 1, &(&1 + 1)) end)

        %{acc | samples: acc.samples + 1, top: top, inclusive: inclusive, modules: modules}

      _ ->
        acc
    end
  end

  defp finish(value, acc) do
    Map.new(value, fn {k, v} -> {Atom.to_string(k), v} end)
    |> Map.put("sampled_peak_vm_bytes", acc.peak)
    |> Map.put("stack_profile", %{
      "sample_count" => acc.samples,
      "interval_ms" => 20,
      "top_frames" => ranks(acc.top),
      "inclusive_frames" => ranks(acc.inclusive),
      "inclusive_modules" =>
        Enum.map(ranks(acc.modules), fn r ->
          %{"module" => r["function"], "samples" => r["samples"]}
        end),
      "limits" =>
        "Statistical live-stack observations, not call counts or exclusive CPU attribution; up to the VM's saved stack depth. Sampling perturbs timings; compare separate unprofiled runs."
    })
  end

  def supported?(r),
    do:
      r["status"] == "completed" and get_in(r, ["summary", "planning_status"]) == "supported" and
        get_in(r, ["summary", "resource_status"]) == "supported"

  def markdown(report) do
    rows =
      Enum.map(report["runs"], fn r ->
        s = r["summary"] || %{}
        t = s["timings"] || %{}

        "| #{r["asset_count"]} | #{r["request_count"]} | #{r["status"]} | #{s["scheduled_count"] || "—"} | #{if(is_number(t["total_ms"]), do: Float.round(t["total_ms"] / 1000, 2), else: "—")} | #{Float.round(r["sampled_peak_vm_bytes"] / 1.0e9, 2)} |\n"
      end)

    [
      "# Constellation scaling observations\n\nAnalysis-only synthetic clustered fleets. Demand, fidelity and bounds are explicit in summary.json.\n\n",
      "| Spacecraft | Requests | Case status | Scheduled | Planning seconds | Sampled VM GB |\n| --- | --- | --- | --- | --- | --- |\n",
      rows,
      "\nStatus and physical planning/resource status must all be supported. Summaries retain counters, assignments, battery margins and compact identity. All model/path/resource checks were computed; dense opportunity diagnostic retention is controlled explicitly. Sampled VM memory is not peak RSS. Stack samples are diagnostic and perturb timing. No operational acceptance or general scaling law is established.\n"
    ]
  end

  defp ranks(counts),
    do:
      counts
      |> Enum.sort_by(fn {name, n} -> {-n, name} end)
      |> Enum.take(40)
      |> Enum.map(fn {name, n} -> %{"function" => name, "samples" => n} end)

  @doc "Common compact fleet controls for chronological RF service, with or without imaging."
  def contact_options do
    budget = %Orbital.MissionAnalysis.Admission{
      workers: 4,
      spacecraft_work: 3_000_000,
      batch_work: 3_000_000,
      result_bytes: 33_554_432,
      retained_bytes: 536_870_912,
      spool_bytes: 536_870_912,
      opportunity_spool_bytes: 536_870_912,
      replay_evaluations: 2_000_000_000,
      output_bytes: 4_294_967_296
    }

    [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      verification_sink: :compact_replay,
      admission: budget,
      anchor_step_s: 30,
      coarse_scan_s: 30,
      time_blocks: true,
      limb_intervals: true,
      prepare_backend: :reference,
      search_backend: :reference,
      certified_interiors: false
    ]
  end
end
