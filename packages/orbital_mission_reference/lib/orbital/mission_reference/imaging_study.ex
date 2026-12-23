defmodule Orbital.MissionReference.ImagingStudy do
  @moduledoc "Synthetic one-day frame collection with a revision-pinned camera and scheduled RF playback."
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

    radio =
      Map.put(
        Orbital.MissionReference.TransceiverStudy.radio!(),
        "transmit_bandwidth_hz",
        12_000_000
      )

    assets =
      Enum.map(
        m["assets"],
        &Map.put(&1, "payloads", %{"imaging" => camera, "transceiver" => radio})
      )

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

    {links, plan} = playback(m, requests)
    requests = requests ++ links
    mission = %{m | "assets" => assets, "requests" => requests, "mission_id" => "imaging_day"}

    study =
      s
      |> Map.put("contact_plan", plan)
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

        recorder = %{
          "id" => "recorder",
          "model" => "data_storage",
          "configuration" => %{
            "capacity_bit" => 2_000_000_000,
            "max_write_bit_s" => 20_000_000,
            "max_read_bit_s" => 10_000_000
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
        |> put_in(["attitude", "assets", id, "pointing_configurations"], %{
          "imaging" => pointing,
          "transceiver" => pointing
        })
        |> put_in(["path_constraints", "assets", id], path)
        |> put_in(["resources", "assets", id], [battery, recorder])
      end)

    {mission, study}
  end

  defp playback(m, images) do
    terminal =
      Application.app_dir(:orbital_mission_reference, "priv/transceiver/terminal.json")
      |> File.read!()
      |> Catalog.decode!()

    params =
      Map.merge(terminal["common"], terminal["transmit"])
      |> put_in(["transmission", "symbol_rates_sps"], [8_388_608])
      |> Map.put("terminal_g_over_t_db_k", 12)

    # The prime-meridian pair also serves the low-inclination orbits.
    sites =
      for lat <- [-50, 50], lon <- [-120, 0, 120] do
        %{
          "id" => "ground-#{lat}-#{lon}",
          "latitude_deg" => if(lon == 0, do: if(lat < 0, do: -32.0, else: 32.0), else: lat),
          "longitude_deg" => lon,
          "minimum_elevation_deg" => 10,
          "altitude_km" => 0
        }
      end

    start = m["epoch_s"]
    stop = start + m["duration_s"]
    members = fn asset -> Enum.map(sites, &(asset <> "-" <> &1["id"])) end

    links =
      for a <- m["assets"], site <- sites do
        %{
          "id" => a["id"] <> "-" <> site["id"],
          "model" => "transceiver",
          "activity_type" => "transmit",
          "target" => site,
          "starts_at_s" => start,
          "ends_at_s" => stop,
          "duration_s" => 1,
          "value" => 3,
          "resource_costs" => %{},
          "parameters" => params
        }
      end

    demands =
      Map.new(m["assets"], fn a ->
        id = a["id"]

        {id,
         %{
           "kind" => "delivery",
           "assets" => [id],
           "members" => members.(id),
           "direction" => "transmit",
           "from_storage" => true,
           "starts_at_s" => start,
           "ends_at_s" => stop,
           "deliver_within_s" => 5400,
           "priority" => 3,
           "min_session_s" => 1,
           "max_session_s" => 300,
           "min_gap_s" => 0
         }}
      end)

    priorities = images |> Enum.with_index() |> Map.new(fn {r, i} -> {r["id"], 1 + rem(i, 5)} end)

    plan = %{
      "captures" => %{"priorities" => priorities, "site_change_s" => 2, "capture_guard_s" => 45},
      "assets" => Map.new(m["assets"], &{&1["id"], %{"links" => 1, "handover_s" => 2}}),
      "terminals" =>
        Map.new(sites, &{&1["id"], %{"antennas" => 1, "setup_s" => 5, "teardown_s" => 5}}),
      "demands" => demands,
      "sample_step_s" => 5,
      "retry_step_s" => 60,
      "max_retries" => 3
    }

    {links, plan}
  end

  def options(_mission) do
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
