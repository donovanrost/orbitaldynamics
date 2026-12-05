defmodule OrbitalOracle.Jobs do
  @moduledoc """
  The oracle's job list, declared as data. Every job drives the library through a public mix task
  or public function; a rename barrier that renames one of them updates only this file.

  Job shapes:

    * `{:task, task_name, args}` - run a mix task with `cwd` set to the job's package directory.
      Any `{:out, relative_path}` or `{:out_dir, relative_path}` in `args` expands to a path in the
      corpus directory.
    * `{:lint_files, corpus_subdir}` - `OrbitalDynamics.Schema.lint_file_report/2` over every json
      file in `study_results/` of the orbital_dynamics package and in the corpus.

  See README.md for the entry point table.
  """

  @generated_at "2026-05-14T00:00:00Z"

  @doc "Package directory name (under packages/) a job's relative paths resolve against."
  def package_dir(:dynamics), do: "orbital_dynamics"
  def package_dir(:mission_reference), do: "orbital_mission_reference"

  @doc "All jobs for the given mode (`:full` or `:quick`) as `{id, package, spec}` tuples."
  def all(mode) do
    schema_jobs() ++ study_jobs(mode) ++ campaign_jobs() ++ export_jobs() ++ mission_jobs(mode)
  end

  defp schema_jobs do
    [
      {"schemas", :dynamics,
       {:task, "orbital_dynamics.schema.export",
        [
          "--all",
          "--directory",
          {:out_dir, "schemas"},
          "--output",
          {:out, "schemas/orbital_dynamics.schema_bundle.v1.json"}
        ]}},
      {"schemas_manifest", :dynamics,
       {:task, "orbital_dynamics.manifest.schema.export",
        ["--output", {:out, "schemas/study_manifest.schema.json"}]}}
    ]
  end

  # Studies that run campaign planners or large Monte Carlo sets; excluded from --quick.
  @slow_studies ~w(leo_constellation_campaign leo_dispersion_monte_carlo)
  # Studies whose manifests the study.run task cannot take (campaign requests).
  @request_studies ~w(leo_constellation_campaign_repair_v2 leo_constellation_campaign_strategy_v3)
  # studies/ files that are artifacts rather than study manifests.
  @non_manifests ~w(accepted_planning_state_simple)

  defp study_jobs(mode) do
    OrbitalOracle.package_path("orbital_dynamics")
    |> Path.join("studies/*.json")
    |> Path.wildcard()
    |> Enum.map(&Path.basename(&1, ".json"))
    |> Enum.reject(&(&1 in @request_studies or &1 in @non_manifests))
    |> Enum.reject(&(mode == :quick and &1 in @slow_studies))
    |> Enum.sort()
    |> Enum.map(fn name ->
      {"study_#{name}", :dynamics,
       {:task, "orbital_dynamics.study.run",
        [
          "--manifest",
          "studies/#{name}.json",
          "--output",
          {:out, "study_results/#{name}.json"},
          "--run-id",
          "#{name}-oracle",
          "--generated-at",
          @generated_at
        ]}}
    end)
  end

  defp campaign_jobs do
    requests = [
      {"repair", "leo_constellation_campaign_repair_v2"},
      {"strategy", "leo_constellation_campaign_strategy_v3"}
    ]

    runs =
      for {type, name} <- requests do
        {"campaign_#{type}", :dynamics,
         {:task, "orbital_dynamics.campaign.run",
          [
            "--type",
            type,
            "--request",
            "studies/#{name}.json",
            "--output",
            {:out, "study_results/#{name}.json"}
          ]}}
      end

    runs ++
      [
        {"campaign_lint", :dynamics,
         {:task, "orbital_dynamics.campaign.lint",
          [
            "--type",
            "repair",
            "--request",
            "studies/leo_constellation_campaign_repair_v2.json",
            "--output",
            {:out, "study_results/campaign_request_lint_v1.json"}
          ]}}
      ]
  end

  defp export_jobs do
    [
      {"policy_bundles", :dynamics,
       {:task, "orbital_dynamics.policy.export",
        ["--all", "--directory", {:out_dir, "study_results"}]}},
      {"manifest_reference", :dynamics,
       {:task, "orbital_dynamics.manifest.reference",
        ["--output", {:out, "study_results/manifest_field_reference.json"}, "--format", "json"]}},
      {"study_demo", :dynamics,
       {:task, "orbital_dynamics.study.demo",
        [
          "--output",
          {:out, "study_results/leo_access_demo.json"},
          "--run-id",
          "leo_access_demo-oracle",
          "--generated-at",
          @generated_at
        ]}},
      {"lint_study_results", :dynamics, {:lint_files, "validation"}}
    ]
  end

  # Mission tasks over packages/orbital_mission_reference/priv/studies. Which studies suit which task is declared here:
  # The constellation_assessment study is left out: 45 s and 280 MB of snapshots.
  # {task suffix, option name, study file base, output kind, extra args, quick?}
  @mission_runs [
    {"run", "manifest", "reference_horizon", :file, ["--compact"], true},
    {"run", "manifest", "reference_illumination", :file, ["--compact"], true},
    {"run", "manifest", "reference_imaging", :file, ["--compact"], true},
    {"run", "manifest", "reference_energy", :file, ["--compact"], false},
    {"run", "manifest", "reference_attitude", :file, ["--compact"], false},
    {"run", "manifest", "reference_solar_eclipse", :file, ["--compact"], false},
    {"run", "manifest", "small_constellation", :file, ["--compact"], false},
    {"run", "manifest", "repeated_service", :file, ["--compact"], false},
    {"operations", "scenario", "availability_operations", :dir, [], true},
    {"operations", "scenario", "wheel_momentum_operations", :dir, [], false},
    {"operations", "scenario", "thermal_cooldown_operations", :dir, [], false},
    {"operations", "scenario", "state_quality_operations", :dir, [], false},
    {"attitude", "study", "illumination_attitude", :dir, [], false},
    {"resolution", "study", "illumination_resolution", :dir, [], false}
  ]

  defp mission_jobs(mode) do
    for {task, option, study, kind, extra, quick?} <- @mission_runs,
        mode == :full or quick? do
      out =
        case kind do
          :file -> ["--output", {:out, "mission/#{task}_#{study}.json"}]
          :dir -> ["--output-dir", {:out_dir, "mission/#{task}_#{study}"}]
        end

      {"mission_#{task}_#{study}", :mission_reference,
       {:task, "orbital_dynamics.mission.#{task}",
        ["--#{option}", "priv/studies/#{study}.json"] ++ out ++ extra}}
    end
  end
end
