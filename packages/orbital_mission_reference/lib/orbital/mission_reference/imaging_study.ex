defmodule Orbital.MissionReference.ImagingStudy do
  @moduledoc "Synthetic one-day frame collection with a revision-pinned camera and allocated playback."
  alias Orbital.Components.Catalog
  alias Orbital.MissionReference.{ConstellationScaling, Design}
  alias Orbital.Imager.Models.Imaging

  def camera! do
    root = Application.app_dir(:orbital_mission_reference, "priv/imaging")
    catalog = Path.join(root, "catalog")

    files =
      Map.new(
        Path.wildcard(Path.join(catalog, "*/*")),
        &{Path.relative_to(&1, catalog), File.read!(&1)}
      )

    {:ok, layer} =
      Catalog.layer(files, %{
        "id" => "camera",
        "namespaces" => ["camera"],
        "distribution" => "public"
      })

    {:ok, snapshot} = Catalog.compose([layer])
    design = Path.join(root, "design.json") |> File.read!() |> Catalog.decode!()
    {:ok, compiled} = Design.compile(design, snapshot)

    {:ok, applied} =
      Design.instantiate(compiled, %{
        "schema_contract" => "operating_conditions.v1",
        "id" => "camera.day",
        "revision" => "1",
        "initial_state" => %{},
        "loads" => %{},
        "environment" => %{},
        "policy" => %{}
      })

    applied.hardware["payloads"]["imaging"]
  end

  def inputs!(size \\ 16, count \\ 256) do
    {m, s} = ConstellationScaling.fleet_day_inputs!("mixed", size, count, 1, "all-day")
    camera = camera!()
    assets = Enum.map(m["assets"], &Map.put(&1, "payloads", %{"imaging" => camera}))

    requests =
      Enum.with_index(m["requests"], fn r, i ->
        clear = (5 + rem(i, 6)) / 10

        %{
          r
          | "model" => "imaging",
            "activity_type" => "image",
            "duration_s" => 10,
            "value" => Imaging.expected_value(1 + rem(i, 5), clear),
            "target" => Map.put(r["target"], "altitude_km", rem(i, 12) / 2 - 0.5),
            "parameters" => %{
              "minimum_elevation_deg" => 10,
              "minimum_target_sun_elevation_deg" => 10,
              "maximum_gsd_m" => 20,
              "cloud_free_probability" => clear
            }
        }
      end)

    mission = %{m | "assets" => assets, "requests" => requests, "mission_id" => "imaging_day"}

    study =
      s
      |> Map.put("study_id", "imaging_day")
      |> Map.put("mission_manifest", "reference_imaging.json")
      |> put_in(["path_constraints", "sample_steps_s"], [5])
      |> put_in(["resources", "sample_steps_s"], [10])
      |> put_in(["path_constraints", "max_evaluations"], 2_000_000_000)
      |> put_in(["resources", "max_evaluations"], 2_000_000_000)
      |> put_in(["attitude", "max_evaluations"], 2_000_000_000)

    study =
      Enum.reduce(assets, study, fn a, acc ->
        id = a["id"]
        path = acc["path_constraints"]["assets"][id]
        pointing = acc["attitude"]["assets"][id]["pointing_configurations"]["illumination"]

        modes =
          Map.new([{"collect", 20}, {"standby", 20}, {"maneuver", 100}], fn {mode, load} ->
            {mode,
             %{
               "power_load_w" => load,
               "data_rate_bit_s" => 0,
               "downlink_rate_cap_bit_s" => 10_000_000
             }}
          end)

        # Retain the Sun-axis constraint. The template's side-looking limb rule
        # is a mirror spacecraft mounting assumption.
        path = %{
          path
          | "modes" => modes,
            "activity_modes" => Map.new(requests, &{&1["id"], "collect"}),
            "rules" => Enum.filter(path["rules"], &(&1["id"] == "sun_axis"))
        }

        contacts =
          for i <- 1..4 do
            stop = m["epoch_s"] + i * 21600

            %{
              "contact_id" => "allocation-#{i}",
              "starts_at_s" => stop - 300,
              "ends_at_s" => stop,
              "rate_bit_s" => 10_000_000,
              "efficiency" => 0.8,
              "source" => "Synthetic allocated playback"
            }
          end

        recorder = %{
          "id" => "recorder",
          "model" => "data_storage",
          "configuration" => %{
            "capacity_bit" => 2_000_000_000,
            "max_write_bit_s" => 20_000_000,
            "max_read_bit_s" => 10_000_000,
            "downlink_contacts" => contacts
          }
        }

        [battery] = acc["resources"]["assets"][id]

        battery =
          update_in(
            battery,
            ["configuration"],
            &Map.merge(&1, %{"initial_wh" => 1000, "capacity_wh" => 1200})
          )

        acc
        |> put_in(["attitude", "assets", id, "pointing_configurations"], %{"imaging" => pointing})
        |> put_in(["path_constraints", "assets", id], path)
        |> put_in(["resources", "assets", id], [battery, recorder])
      end)

    {mission, study}
  end

  def options(mission) do
    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"], %{"priority" => &1["value"], "demand_s" => &1["duration_s"]}}
      )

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
      certified_interiors: false,
      shared_demand: %{sites: sites, site_change_s: 2, workers: 4}
    ]
  end
end
