defmodule Orbital.Workspace.TestPlan do
  @moduledoc """
  Decides which projects' tests (and gate steps) a change affects. Shared by `mix orbital.test`
  and `mix orbital.gate --affected`, so that both agree.

  ## Units

  A unit is the Cargo workspace or one Mix project with its own `mix test`: a library below `packages/` (`:package`),
  an application below `apps/` (`:app`) or the workspace tools project itself (`:tools`).

  ## Mapping changed files to units

  The first matching rule wins:

    0. Workspace Rust sources and replay inputs select Cargo and downstream Mix entry points.
       Member library roots, Cargo manifests and locks, and `mix.exs` select the tools audit.
       Root Cargo files select all entry points.
    1. Workspace-wide files (`packages.exs`, `.tool-versions`, `.formatter.exs`, `mix.lock`
       at the root, `tools/gate`, `tools/test`) select every unit.
    2. Markdown files (`*.md`) select nothing, except the ones a test reads. That list is
       `doc_readers/0`: `packages/orbital_dynamics/README.md` and
       `docs/**` (read by the level 5 workflow test in orbital_dynamics). Add to it when
       a test starts reading a markdown file.
    3. `packages/orbital_fixtures/<dir>/**` selects `orbital_fixtures` and every package that has
       a symlink named `<dir>` pointing into `orbital_fixtures` (detected on disk, see
       `fixture_links/1`).
    4. `packages/<pkg>/**` selects `<pkg>`; `apps/<app>/**` selects `<app>`;
       `tools/orbital_workspace_tools/**` selects the tools project.
    5. `tools/build_rust_nif` selects each project referencing it in `mix.exs` or `native/*/build`.
    6. Shared files in `tools/test_support/` select units that load them in `test/test_helper.exs`.
    7. Anything else (the root README, ...) selects
       nothing.

  ## Expansion

  Selected libraries are expanded to every library that depends on them (`Gate.select/3`).
  An application is included when it is selected itself, or when it depends on a selected
  library. The tools project is never a dependent. With `dependents: false` nothing is
  expanded.
  """

  alias Orbital.Workspace.Gate

  @workspace_files ~w(packages.exs .tool-versions .formatter.exs mix.lock tools/gate tools/test)

  @doc_readers [
    {"packages/orbital_dynamics/README.md", :orbital_dynamics},
    {"docs/", :orbital_dynamics}
  ]

  @observation "packages/orbital_bench/native/observation"
  @articulation "crates/orbital_attitude_articulation"
  @phase "crates/orbital_attitude_phase"
  @slew "crates/orbital_attitude_slew"
  @envelope "crates/orbital_attitude_envelope"
  @agility "crates/orbital_attitude_agility"
  @plant "crates/orbital_attitude_wheel_plant"
  @simulation "crates/orbital_attitude_simulation"
  @vehicle "crates/orbital_attitude_vehicle"
  @attitude_support "crates/orbital_attitude_test_support"
  @control "crates/orbital_attitude_control"
  @fit "crates/orbital_estimation_fit"
  @measurement "crates/orbital_estimation_measurement"
  @filter "crates/orbital_estimation_filter"
  @navigation "crates/orbital_estimation_navigation"
  @balance "crates/orbital_mission_analysis_power_balance"
  @circuit "crates/orbital_mission_analysis_battery_circuit"
  @propulsion "crates/orbital_propulsion_system"
  @energy "crates/orbital_resources_energy"
  @projection "crates/orbital_resources_projection"
  @shadow "crates/orbital_resources_shadow_observation"
  @rotation "crates/orbital_foundation_rotation"
  @tag_crate "crates/orbital_foundation_estimate_tag"
  @orientation "crates/orbital_orientation"
  @network "crates/orbital_contacts_network"
  @contention "crates/orbital_contacts_contention"
  @feasibility "crates/orbital_campaign_feasibility"
  @strategy "crates/orbital_campaign_strategy"
  @repair "crates/orbital_replanning_repair"
  @ranking "crates/orbital_optimization_ranking"
  @search "crates/orbital_optimization_search"
  @access "crates/orbital_events_access"
  @capacity "crates/orbital_contacts_capacity"
  @link_pass "crates/orbital_link_pass"
  @ledger "crates/orbital_data_storage_ledger"
  @recorder "crates/orbital_data_storage_recorder"
  @timeline "crates/orbital_mission_analysis_timeline"
  @sgp4_ephemeris "crates/orbital_sgp4_ephemeris"
  @sgp4 "crates/orbital_sgp4_model"
  @surface_forces "crates/orbital_astro_surface_forces"
  @gravity "crates/orbital_astro_gravity"
  @numerical "crates/orbital_astro_numerical"
  @forces "crates/orbital_astro_forces"
  @ephemeris_wire "packages/orbital_astro/native/ephemeris_wire"
  @ephemeris "crates/orbital_astro_ephemeris"
  @j2 "crates/orbital_j2"
  @trajectory "crates/orbital_trajectory"
  @orientation_wire "packages/orbital_astro/native/orientation_wire"
  @trajectory_nif "packages/orbital_astro/native/trajectory_nif"
  @articulated "crates/orbital_mission_analysis_articulated"
  @electrothermal "crates/orbital_mission_analysis_electrothermal"
  @power_loop "crates/orbital_mission_analysis_power_loop"
  @solar "crates/orbital_mission_analysis_solar"
  @thermal "crates/orbital_mission_analysis_thermal"
  @platform "packages/orbital_mission_analysis/native/platform"
  @reflector_illumination "crates/orbital_reflector_illumination"
  @resource_mesh "crates/orbital_mission_analysis_mesh"
  @resource_hold "crates/orbital_mission_analysis_hold"
  @illumination "packages/orbital_reflector/native/illumination"

  @inventory_path Path.expand("../../../../../crates/members", __DIR__)
  @external_resource @inventory_path
  @inventory Orbital.Workspace.CargoInventory.parse!(File.read!(@inventory_path))
  @cargo_members Map.new(@inventory, fn {dir, member} -> {dir, member.owner} end)
  # The third field is the dependency kind reported by Cargo (nil means normal).
  @cargo_edges [
    {"crates/ardatz", "crates/denbora", nil},
    {"crates/ardatz", "crates/neurri", nil},
    {"crates/ardatz", @rotation, nil},
    {"packages/orbital_estimation/native/estimation", @measurement, nil},
    {@measurement, @orientation, nil},
    {"packages/orbital_estimation/native/estimation", @fit, nil},
    {"packages/orbital_estimation/native/estimation", @filter, nil},
    {@repair, @strategy, nil},
    {@platform, @resource_hold, nil},
    {@resource_hold, @resource_mesh, nil},
    {@resource_hold, @trajectory, nil},
    {@platform, @resource_mesh, nil},
    {@illumination, @reflector_illumination, nil},
    {@reflector_illumination, @trajectory, nil},
    {"packages/orbital_campaign/native/feasibility", @feasibility, nil},
    {"packages/orbital_campaign/native/strategy", @strategy, nil},
    {"packages/orbital_replanning/native/repair", @repair, nil},
    {@orientation_wire, @orientation, nil},
    {"packages/orbital_astro/native/earth_orientation", @orientation_wire, nil},
    {"packages/orbital_events/native/access", @orientation_wire, nil},
    {@access, @orientation, nil},
    {@access, @trajectory, nil},
    {"packages/orbital_events/native/access", @access, nil},
    {"packages/orbital_contacts/native/network", @network, nil},
    {"packages/orbital_contacts/native/contention", @contention, nil},
    {"packages/orbital_optimization/native/ranking", @ranking, nil},
    {"packages/orbital_optimization/native/search", @search, nil},
    {"packages/orbital_resources/native/resources", @energy, nil},
    {"packages/orbital_resources/native/resources", @projection, nil},
    {@projection, @recorder, nil},
    {"packages/orbital_contacts/native/capacity", @capacity, nil},
    {"packages/orbital_propulsion/native/propulsion", @propulsion, nil},
    {@propulsion, @rotation, nil},
    {"crates/orbital_maneuver_design_budget", @propulsion, nil},
    {@link_pass, @rotation, nil},
    {"packages/orbital_link/native/pass_capacity", @link_pass, nil},
    {"packages/orbital_maneuver_design/native/maneuver_design",
     "crates/orbital_maneuver_design_budget", nil},
    {"packages/orbital_maneuver_design/native/maneuver_design",
     "crates/orbital_maneuver_design_targeting", nil},
    {@feasibility, @recorder, nil},
    {@ledger, @recorder, nil},
    {"packages/orbital_mission_analysis/native/scheduling",
     "crates/orbital_mission_analysis_scheduling", nil},
    {@timeline, @recorder, nil},
    {"packages/orbital_mission_analysis/native/timeline", @timeline, nil},
    {"packages/orbital_data_storage/native/recorder", @ledger, nil},
    {"packages/orbital_data_storage/native/recorder", @recorder, nil},
    {@sgp4_ephemeris, @sgp4, nil},
    {@sgp4_ephemeris, @orientation, nil},
    {@sgp4_ephemeris, @trajectory, nil},
    {"packages/orbital_sgp4/native/sgp4", @sgp4, nil},
    {"crates/grabitate", "crates/neurri", nil},
    {"crates/orbita", "crates/ardatz", nil},
    {"crates/orbita", "crates/denbora", nil},
    {"crates/orbita", "crates/grabitate", nil},
    {"crates/orbita", "crates/neurri", nil},
    {"crates/orbita", @numerical, nil},
    {"packages/orbital_astro/native/gravity_field", @gravity, nil},
    {"packages/orbital_astro/native/surface_forces", @surface_forces, nil},
    {@surface_forces, @trajectory, nil},
    {@trajectory, @orientation, nil},
    {@trajectory, @j2, nil},
    {"packages/orbital_astro/native/numerical", @numerical, nil},
    {"packages/orbital_astro/native/numerical", @forces, nil},
    {"packages/orbital_astro/native/numerical", @ephemeris, nil},
    {"packages/orbital_astro/native/numerical", @ephemeris_wire, nil},
    {"packages/orbital_astro/native/numerical", @surface_forces, nil},
    {"packages/orbital_astro/native/numerical", @trajectory, nil},
    {@numerical, @j2, nil},
    {@numerical, @trajectory, nil},
    {@ephemeris, @trajectory, nil},
    {@forces, @ephemeris, nil},
    {@forces, @numerical, nil},
    {@forces, @surface_forces, nil},
    {@forces, @trajectory, nil},
    {@ephemeris_wire, @ephemeris, nil},
    {"packages/orbital_astro/native/ephemeris", @ephemeris_wire, nil},
    {"packages/orbital_astro/native/ephemeris", @ephemeris, nil},
    {"packages/orbital_astro/native/earth_orientation", @orientation, nil},
    {"packages/orbital_astro/native/j2_batch", @j2, nil},
    {@trajectory_nif, @orientation_wire, nil},
    {@trajectory_nif, @trajectory, nil},
    {@simulation, @trajectory, nil},
    {@simulation, @control, nil},
    {"packages/orbital_coverage/native/coverage", @trajectory, nil},
    {"packages/orbital_mission_analysis/native/resource", @balance, nil},
    {"packages/orbital_mission_analysis/native/resource", @circuit, nil},
    {@articulated, @articulation, nil},
    {@articulated, @phase, nil},
    {@articulated, @solar, nil},
    {@articulated, @balance, nil},
    {@articulated, @power_loop, nil},
    {@articulated, @resource_mesh, nil},
    {@articulated, @trajectory, nil},
    {@platform, @articulation, nil},
    {@platform, @articulated, nil},
    {@platform, @power_loop, nil},
    {@platform, @balance, nil},
    {@platform, @circuit, nil},
    {@electrothermal, @power_loop, nil},
    {@electrothermal, @thermal, nil},
    {@platform, @electrothermal, nil},
    {@electrothermal, @phase, nil},
    {@electrothermal, @trajectory, nil},
    {@electrothermal, @resource_mesh, nil},
    {@electrothermal, @solar, nil},
    {@electrothermal, @balance, nil},
    {@electrothermal, @circuit, nil},
    {@power_loop, @balance, nil},
    {@power_loop, @circuit, nil},
    {@power_loop, @solar, nil},
    {@power_loop, @resource_mesh, nil},
    {@solar, @trajectory, nil},
    {@solar, @phase, nil},
    {@platform, @phase, nil},
    {@platform, @solar, nil},
    {"packages/orbital_mission_analysis/native/solar", @solar, nil},
    {@platform, @thermal, nil},
    {"packages/orbital_mission_analysis/native/resource", @thermal, nil},
    {"packages/orbital_mission_analysis/native/resource", @power_loop, nil},
    {"packages/orbital_mission_analysis/native/resource", @electrothermal, nil},
    {@platform, @trajectory, nil},
    {@illumination, @trajectory, nil},
    {@platform, @trajectory_nif, nil},
    {@illumination, @trajectory_nif, nil},
    {@observation, @plant, nil},
    {@observation, @control, nil},
    {@observation, @navigation, nil},
    {@observation, @tag_crate, nil},
    {@observation, @shadow, nil},
    {@control, @attitude_support, "dev"},
    {@simulation, @attitude_support, "dev"},
    {"packages/orbital_attitude/native/control_target", @attitude_support, "build"},
    {@control, @plant, "dev"},
    {@articulation, @rotation, nil},
    {@control, @rotation, nil},
    {@vehicle, @rotation, nil},
    {@control, @vehicle, nil},
    {@simulation, @vehicle, nil},
    {@agility, @vehicle, nil},
    {@envelope, @vehicle, nil},
    {@slew, @vehicle, nil},
    {@agility, @rotation, nil},
    {@slew, @control, "dev"},
    {@slew, @agility, nil},
    {@slew, @rotation, nil},
    {@slew, @envelope, nil},
    {"packages/orbital_attitude/native/dynamics", @slew, nil},
    {@envelope, @agility, nil},
    {@envelope, @rotation, nil},
    {"packages/orbital_attitude/native/dynamics", @envelope, nil},
    {"packages/orbital_attitude/native/dynamics", @agility, nil},
    {@plant, @rotation, nil},
    {@simulation, @rotation, nil},
    {@observation, @rotation, nil},
    {"packages/orbital_attitude/native/dynamics", @rotation, nil},
    {"packages/orbital_attitude/native/control_target", @rotation, nil},
    {"packages/orbital_attitude/native/control_target", @rotation, "build"},
    {@navigation, @tag_crate, nil},
    {@shadow, @tag_crate, nil},
    {"packages/orbital_attitude/native/dynamics", @simulation, nil},
    {"packages/orbital_attitude/native/control_target", @control, nil},
    {"packages/orbital_attitude/native/control_target", @control, "build"}
  ]
  @shared_adapters for {_, to, _} <- @cargo_edges,
                       not is_map_key(@cargo_members, to),
                       uniq: true,
                       do: to
  @entry_points [@plant, @observation, @control, @navigation, @shadow]
  @gravity_truth "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field"
  @navigation_source "packages/orbital_estimation/test/fixtures/full_force_pv.csv"
  @cargo_inputs %{
    "packages/orbital_estimation/test/fixtures/measurement_arc.txt" => [@measurement, @fit],
    "packages/orbital_estimation/test/fixtures/fit_arc.txt" => [@fit],
    "packages/orbital_mission_analysis/test/fixtures/thermal_network.txt" => [@thermal],
    "packages/orbital_resources/test/fixtures/energy.txt" => [@energy],
    "packages/orbital_resources/test/fixtures/projection.txt" => [@projection],
    "packages/orbital_contacts/test/fixtures/network.txt" => [@network],
    "packages/orbital_estimation/test/fixtures/filter_update.txt" => [@filter],
    "packages/orbital_contacts/test/fixtures/capacity.txt" => [@capacity],
    "packages/orbital_sgp4/native/sgp4/LICENSE.python-sgp4" => [@sgp4],
    "packages/orbital_sgp4/native/sgp4/LICENSE.sidereon" => [@sgp4],
    "packages/orbital_data_storage/test/fixtures/recorder.txt" => [@recorder],
    "packages/orbital_mission_analysis/test/fixtures/timeline.txt" => [@timeline],
    "packages/orbital_astro/test/fixtures/gravity/static.txt" => [@gravity],
    "packages/orbital_astro/test/fixtures/third_body/acceleration.csv" => [@ephemeris],
    "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_srp/spots.csv" => [
      @surface_forces
    ],
    (@gravity_truth <> "/spot.csv") => [@gravity],
    (@gravity_truth <> "/oracle.csv") => [@gravity],
    "packages/orbital_resources/test/fixtures/shadow_observation" => [@shadow],
    (@control <> "/tests/data/acquisition_6.txt") => [@control, @simulation],
    "packages/orbital_attitude/test/fixtures/dynamics_baseline" => [@control, @simulation],
    "packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_sequential/reference.csv" =>
      [@navigation],
    @navigation_source => [@navigation, @observation]
  }
  def cargo_inventory, do: @inventory
  def cargo_members, do: @cargo_members
  def cargo_edges, do: @cargo_edges
  def cargo_inputs, do: @cargo_inputs

  @cargo %{
    members: @cargo_members,
    edges: @cargo_edges,
    entry_points: @entry_points,
    adapters: @shared_adapters,
    inputs: @cargo_inputs
  }

  def cargo_owner(dir), do: cargo_owner(dir, @cargo_members)

  defp cargo_owner(dir, members) do
    Map.get_lazy(members, dir, fn ->
      case Path.split(dir) do
        ["packages", owner | _] -> String.to_existing_atom(owner)
        _ -> raise ArgumentError, "Unregistered crate directory: #{dir}"
      end
    end)
  end

  # Follow consumers through shared crates without expanding their entire Mix layer.
  @doc false
  def cargo_owners(changed, edges \\ @cargo_edges) do
    affected_owners(changed, %{@cargo | edges: edges})
  end

  defp affected_owners(changed, cargo) do
    consumers = for {from, to, _kind} <- cargo.edges, to in changed, from not in changed, do: from

    if consumers == [] do
      for dir <- changed,
          dir in cargo.entry_points or not is_map_key(cargo.members, dir),
          uniq: true do
        cargo_owner(dir, cargo.members)
      end
    else
      affected_owners(Enum.uniq(consumers ++ changed), cargo)
    end
  end

  @tools_name :orbital_workspace_tools

  @type unit :: %{dir: Path.t(), kind: :package | :app | :tools | :cargo, edges: [map()]}
  @type entry :: %{
          name: atom(),
          kind: :package | :app | :tools | :cargo,
          dir: Path.t(),
          reasons: [String.t()]
        }
  @type source :: :all | {:names, [String.t()]} | {:files, [String.t()]}

  @doc "Files whose changes select every unit."
  def workspace_files, do: @workspace_files

  @doc "Markdown files (or directory prefixes) that tests read, with the unit they select."
  def doc_readers, do: @doc_readers

  @doc "The units of the workspace: the discovered projects, Cargo workspace and tools."
  @spec units(Path.t(), map()) :: %{atom() => unit()}
  def units(root, discovered) do
    tools_dir = Path.join(root, "tools/orbital_workspace_tools")

    units =
      Map.new(discovered, fn {name, info} -> {name, Map.take(info, [:dir, :kind, :edges])} end)

    units =
      if File.regular?(Path.join(root, "Cargo.toml")),
        do: Map.put(units, :cargo, %{dir: root, kind: :cargo, edges: []}),
        else: units

    if File.regular?(Path.join(tools_dir, "mix.exs")),
      do: Map.put(units, @tools_name, %{dir: tools_dir, kind: :tools, edges: []}),
      else: units
  end

  @doc """
  Finds the symlinks from packages into `orbital_fixtures`. Returns `%{link_name => [package]}`,
  for example `%{"studies" => [:orbital_bench, ...]}`.
  """
  @spec fixture_links(Path.t()) :: %{String.t() => [atom()]}
  def fixture_links(root) do
    fixtures = Path.join(root, "packages/orbital_fixtures")

    for path <- Path.wildcard(Path.join(root, "packages/*/*")),
        {:ok, %File.Stat{type: :symlink}} <- [File.lstat(path)],
        {:ok, target} <- [File.read_link(path)],
        String.starts_with?(Path.expand(target, Path.dirname(path)), fixtures <> "/"),
        reduce: %{} do
      acc ->
        package = path |> Path.dirname() |> Path.basename() |> String.to_atom()
        Map.update(acc, Path.basename(path), [package], &Enum.sort([package | &1]))
    end
  end

  @doc """
  Classifies one changed file (relative to the workspace root).

  Returns `{:all, reason}`, `{:units, [name], reason}` or `{:ignored, reason}`.
  """
  @spec classify(String.t(), %{atom() => unit()}, %{String.t() => [atom()]}) ::
          {:all, String.t()} | {:units, [atom()], String.t()} | {:ignored, String.t()}
  def classify(file, units, links), do: classify(file, units, links, @cargo)

  @doc false
  def classify(file, units, links, cargo) do
    segments = Path.split(file)

    audit =
      if Path.basename(file) in ["Cargo.toml", "Cargo.lock", "mix.exs"],
        do: [@tools_name],
        else: []

    matches = fn path -> file == path or String.starts_with?(file, path <> "/") end
    member = cargo_member(file, cargo.members)
    adapter = Enum.find(cargo.adapters, matches)
    input = Enum.find_value(cargo.inputs, fn {path, dirs} -> if matches.(path), do: dirs end)

    cond do
      file in ["Cargo.toml", "Cargo.lock"] ->
        units_for(
          units,
          [:cargo, @tools_name | affected_owners(Map.keys(cargo.members), cargo)],
          "workspace #{file}"
        )

      file == ".github/workflows/ci.yml" ->
        units_for(units, [@tools_name], "Cargo cache inputs #{file}")

      file in ["crates/members", "tools/check_portable_targets", "tools/cargo_consumer_deps"] ->
        units_for(units, [:cargo, @tools_name], "Cargo target inventory #{file}")

      file in ~w(examples/propagation_replay_consumer/src/frames.820497600 examples/propagation_replay_consumer/src/resources.820497600) ->
        units_for(
          units,
          [:cargo, :orbital_studies, :orbital_mission_analysis, :orbital_dynamics | audit],
          "shared dated inputs #{file}"
        )

      matches.("examples/propagation_replay_consumer") ->
        units_for(
          units,
          [:cargo, :orbital_studies, :orbital_mission_analysis | audit],
          "propagation replay #{file}"
        )

      matches.("examples/propulsion_consumer") ->
        units_for(units, [:cargo, :orbital_propulsion | audit], "propulsion example #{file}")

      matches.("examples/maneuver_budget_consumer") ->
        units_for(units, [:cargo, :orbital_maneuver_design | audit], "maneuver budget #{file}")

      matches.("examples/maneuver_targeting_consumer") ->
        units_for(units, [:cargo, :orbital_maneuver_design | audit], "targeting replay #{file}")

      matches.("examples/shadow_continuity_consumer") ->
        units_for(units, [:cargo, :orbital_resources | audit], "shadow continuity #{file}")

      matches.("examples/resource_replay_consumer") ->
        units_for(units, [:cargo, :orbital_mission_analysis | audit], "resource replay #{file}")

      matches.("examples/fixed_observation_consumer") ->
        units_for(units, [:cargo, :orbital_dynamics | audit], "fixed observation #{file}")

      matches.("examples/navigation_replay_consumer") or
          matches.("examples/navigation_maneuver_consumer") ->
        units_for(units, [:cargo, :orbital_dynamics | audit], "navigation replay #{file}")

      matches.("examples/mission_planning") or matches.("examples/contested_schedule_consumer") ->
        units_for(units, [:cargo, :orbital_dynamics | audit], "mission replay #{file}")

      matches.("examples/attitude_control_consumer") or matches.("examples/astro_consumer") or
        matches.("examples/attitude_simulation_consumer") or matches.("examples/gravity_consumer") or
        matches.("examples/grabitate_consumer") or
        matches.("examples/orbita_consumer") or
        matches.("examples/orbit_clock_consumer") or
        matches.("examples/orbit_direct_consumer") or
        matches.("examples/surface_forces_consumer") or
        matches.("examples/link_pass_consumer") or
        matches.("examples/access_windows_consumer") or
        matches.("examples/power_loop_consumer") or
        matches.("examples/articulated_array_consumer") or
        matches.("examples/platform_illumination_consumer") or
        matches.("examples/ephemeris_consumer") or
        matches.("examples/numerical_consumer") or
        matches.("examples/body_gravity_consumer") or
        matches.("examples/earth_frame_consumer") or
        matches.("examples/moving_frame_consumer") or
        matches.("examples/solar_array_consumer") or
        matches.("examples/battery_consumer") or matches.("examples/energy_consumer") or
        matches.("examples/resource_projection_consumer") or
        matches.("examples/data_storage_consumer") or
        matches.("examples/thermal_network_consumer") or
        matches.("examples/timeline_consumer") or
        matches.("examples/contact_network_consumer") or
        matches.("examples/contact_contention_consumer") or
        matches.("examples/campaign_feasibility_consumer") or
        matches.("examples/campaign_strategy_consumer") or
        matches.("examples/replanning_repair_consumer") or
        matches.("examples/candidate_ranking_consumer") or
        matches.("examples/search_generation_consumer") or
        matches.("examples/shared_demand_consumer") or
        matches.("examples/estimation_fit_consumer") or
        matches.("examples/estimation_measurement_consumer") or
        matches.("examples/estimation_filter_consumer") or
        matches.("examples/contact_capacity_consumer") or
        matches.("examples/attitude_slew_consumer") or
        matches.("examples/attitude_envelope_consumer") or
        matches.("examples/attitude_agility_consumer") or matches.("examples/sgp4_consumer") or
          file in ["tools/test_rust", "tools/check_rust_consumers"] ->
        units_for(units, [:cargo | audit], "external Cargo consumer #{file}")

      matches.("crates") and Path.basename(file) == "Cargo.toml" and is_nil(member) ->
        units_for(units, [:cargo, @tools_name], "unregistered crate #{file}")

      member ->
        audit = if file == member <> "/src/lib.rs", do: [@tools_name], else: audit
        readers = if input, do: Enum.uniq([member | input]), else: [member]

        units_for(
          units,
          [:cargo | affected_owners(readers, cargo) ++ audit],
          "Cargo input #{file}"
        )

      adapter ->
        units_for(
          units,
          affected_owners([adapter], cargo) ++ audit,
          "shared Rust adapter #{file}"
        )

      input ->
        ["packages", package | _] = segments
        witnesses = if file == @navigation_source, do: [:orbital_dynamics], else: []

        units_for(
          units,
          [:cargo, String.to_atom(package) | affected_owners(input, cargo) ++ witnesses ++ audit],
          "Cargo input #{file}"
        )

      file == "tools/build_rust_nif" ->
        callers = readers(units, "mix.exs", file) ++ readers(units, "native/*/build", file)
        units_for(units, callers, "shared Rust NIF build")

      match?(["tools", "test_support", _ | _], segments) ->
        units_for(
          units,
          readers(units, "test/test_helper.exs", file),
          "test helper loads #{file}"
        )

      file in @workspace_files ->
        {:all, "workspace-wide file #{file}"}

      Path.extname(file) == ".md" ->
        case doc_reader(file) do
          nil -> {:ignored, "documentation"}
          name -> units_for(units, [name], "test reads #{file}")
        end

      match?(["packages", "orbital_fixtures", dir, _ | _] when is_map_key(links, dir), segments) ->
        ["packages", "orbital_fixtures", dir | _] = segments
        linked = [:orbital_fixtures | Map.fetch!(links, dir)]
        units_for(units, linked, "fixture #{file} (linked as #{dir}/)")

      match?(["packages", _pkg, _ | _], segments) ->
        ["packages", pkg | _] = segments
        units_for(units, [String.to_atom(pkg) | audit], "changed #{file}")

      match?(["apps", _app, _ | _], segments) ->
        ["apps", app | _] = segments
        units_for(units, [String.to_atom(app) | audit], "changed #{file}")

      match?(["tools", "orbital_workspace_tools", _ | _], segments) ->
        units_for(units, [@tools_name], "changed #{file}")

      audit != [] ->
        units_for(units, audit, "audit #{file}")

      true ->
        {:ignored, "no tests depend on it"}
    end
  end

  defp readers(units, path, file) do
    for {name, unit} <- units,
        source_path <- Path.wildcard(Path.join(unit.dir, path)),
        {:ok, source} <- [File.read(source_path)],
        String.contains?(source, file),
        do: name
  end

  defp doc_reader(file) do
    Enum.find_value(@doc_readers, fn {path, name} ->
      if file == path or (String.ends_with?(path, "/") and String.starts_with?(file, path)),
        do: name
    end)
  end

  # Manifest changes include deleted and not-yet-registered companions.
  # Never attribute those to the enclosing primary.
  defp cargo_member(file, members) do
    if Path.basename(file) == "Cargo.toml" do
      dir = Path.dirname(file)
      if Map.has_key?(members, dir), do: dir
    else
      nearest_member(file, members)
    end
  end

  defp nearest_member(path, members) when is_map_key(members, path), do: path

  defp nearest_member(path, members) do
    parent = Path.dirname(path)
    if parent != path, do: nearest_member(parent, members)
  end

  defp units_for(units, names, reason) do
    case Enum.filter(names, &Map.has_key?(units, &1)) do
      [] -> {:ignored, "not an existing project (#{reason})"}
      existing -> {:units, existing |> Enum.uniq() |> Enum.sort(), reason}
    end
  end

  @doc """
  Builds the selection for `source` (`:all`, `{:names, names}` or `{:files, files}`).

  Options: `dependents: false` skips the expansion to dependents. `links:` overrides the
  detected fixture links. Returns `%{entries: [entry], ignored: [{file, why}]}`; entries are
  Cargo first, libraries in dependency order, then applications and tools.
  """
  @spec select(Path.t(), map(), source(), keyword()) :: %{entries: [entry()], ignored: [tuple()]}
  def select(root, discovered, source, opts \\ []) do
    units = units(root, discovered)
    dependents = Keyword.get(opts, :dependents, true)
    links = Keyword.get_lazy(opts, :links, fn -> fixture_links(root) end)

    {roots, ignored} = roots(source, units, links)

    root_libraries = for {name, _} <- roots, units[name].kind == :package, do: name

    libraries =
      for name <- Gate.select(discovered, root_libraries, dependents: dependents), do: name

    others =
      for {name, %{kind: kind}} <- Enum.sort(units), kind in [:app, :tools], do: name

    entries =
      for name <- [:cargo] ++ libraries ++ others,
          Map.has_key?(units, name),
          reasons = reasons(name, units, roots, dependents),
          reasons != [] do
        %{name: name, kind: units[name].kind, dir: units[name].dir, reasons: reasons}
      end

    %{entries: entries, ignored: ignored}
  end

  defp roots(:all, units, _links),
    do: {Map.new(units, fn {name, _} -> {name, ["--all"]} end), []}

  defp roots({:names, names}, units, _links) do
    roots =
      for name <- names, resolved <- [resolve_name!(name, units)], into: %{} do
        {resolved, ["named on the command line"]}
      end

    roots =
      if Map.has_key?(units, :cargo) and
           Enum.any?(Map.values(@cargo_members), &Map.has_key?(roots, &1)),
         do: Map.put(roots, :cargo, ["Cargo owner named on the command line"]),
         else: roots

    {roots, []}
  end

  defp roots({:files, files}, units, links) do
    classified = for file <- Enum.sort(files), do: {file, classify(file, units, links)}

    case Enum.find(classified, &match?({_, {:all, _}}, &1)) do
      {_file, {:all, reason}} ->
        {Map.new(units, fn {name, _} -> {name, [reason]} end), ignored(classified)}

      nil ->
        roots =
          for {_file, {:units, names, reason}} <- classified,
              name <- names,
              reduce: %{} do
            acc -> Map.update(acc, name, [reason], &(&1 ++ [reason]))
          end

        {roots, ignored(classified)}
    end
  end

  defp ignored(classified), do: for({file, {:ignored, why}} <- classified, do: {file, why})

  # Package, application or tools names, with or without the `orbital_` prefix.
  defp resolve_name!(name, units) do
    name = to_string(name)

    aliases =
      if name == "tools", do: [Atom.to_string(@tools_name)], else: [name, "orbital_" <> name]

    Enum.find_value(units, fn {unit, _} ->
      if Atom.to_string(unit) in aliases, do: unit
    end) ||
      raise Mix.Error,
        message:
          "unknown package #{inspect(name)} (known: #{units |> Map.keys() |> Enum.sort() |> Enum.join(", ")})"
  end

  defp reasons(name, units, roots, dependents) do
    case Map.get(roots, name, []) do
      [] ->
        if dependents and units[name].kind in [:package, :app] do
          for root_name <- Enum.sort(Map.keys(roots)),
              units[root_name].kind == :package,
              reaches?(units, name, root_name),
              do: "depends on #{root_name}"
        else
          []
        end

      own ->
        own
    end
  end

  defp reaches?(units, from, target), do: reaches?(units, [from], target, MapSet.new())

  defp reaches?(_units, [], _target, _seen), do: false

  defp reaches?(units, [next | rest], target, seen) do
    cond do
      MapSet.member?(seen, next) ->
        reaches?(units, rest, target, seen)

      true ->
        deps = for edge <- Map.get(units, next, %{edges: []}).edges, do: edge.to
        target in deps or reaches?(units, deps ++ rest, target, MapSet.put(seen, next))
    end
  end

  @doc """
  Lists the files that changed against the merge-base of `base` and HEAD: committed, staged and
  unstaged changes plus untracked files (not ignored). Paths are relative to `root`.
  """
  @spec changed_files(Path.t(), String.t()) :: %{
          base: String.t(),
          merge_base: String.t(),
          files: [String.t()]
        }
  def changed_files(root, base \\ "main") do
    base = resolve_base(root, base)
    merge_base = git!(root, ["merge-base", base, "HEAD"]) |> String.trim()
    tracked = git!(root, ["diff", "--name-only", "--no-renames", "--relative", "-z", merge_base])
    untracked = git!(root, ["ls-files", "--others", "--exclude-standard", "-z"])

    files =
      (String.split(tracked, <<0>>, trim: true) ++ String.split(untracked, <<0>>, trim: true))
      |> Enum.uniq()
      |> Enum.sort()

    %{base: base, merge_base: merge_base, files: files}
  end

  defp resolve_base(root, "main") do
    cond do
      git_ok?(root, ["rev-parse", "--verify", "--quiet", "main^{commit}"]) -> "main"
      git_ok?(root, ["rev-parse", "--verify", "--quiet", "origin/main^{commit}"]) -> "origin/main"
      true -> raise Mix.Error, message: "no `main` or `origin/main` ref; pass --base REF"
    end
  end

  defp resolve_base(_root, base), do: base

  defp git_ok?(root, args),
    do: match?({_, 0}, System.cmd("git", args, cd: root, stderr_to_stdout: true))

  defp git!(root, args) do
    case System.cmd("git", args, cd: root, stderr_to_stdout: true) do
      {out, 0} ->
        out

      {out, _} ->
        raise Mix.Error, message: "git #{Enum.join(args, " ")} failed: #{String.trim(out)}"
    end
  end

  @doc """
  Formats `reasons` for display: the "depends on" reasons are merged into one list, and long
  lists are cut after two items with a count.
  """
  @spec describe([String.t()]) :: String.t()
  def describe(reasons) do
    {deps, others} = Enum.split_with(reasons, &String.starts_with?(&1, "depends on "))
    deps = Enum.map(deps, &String.replace_prefix(&1, "depends on ", ""))

    parts = others ++ if(deps == [], do: [], else: ["depends on " <> Enum.join(deps, ", ")])
    {shown, rest} = Enum.split(parts, 2)
    text = Enum.join(shown, "; ") <> if(rest == [], do: "", else: " (+#{length(rest)} more)")
    if String.length(text) > 110, do: String.slice(text, 0, 107) <> "...", else: text
  end
end
