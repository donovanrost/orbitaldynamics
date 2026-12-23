defmodule Orbital.MissionReference.TransceiverStudy do
  @moduledoc "Synthetic dual-band terminal service with preloaded playback and end-of-day downlink."
  alias Orbital.Components.Catalog
  alias Orbital.MissionReference.{ConstellationScaling, Design}

  def radio! do
    root = Application.app_dir(:orbital_mission_reference, "priv/transceiver")
    catalog = Path.join(root, "catalog")

    files =
      Map.new(
        Path.wildcard(Path.join(catalog, "*/*")),
        &{Path.relative_to(&1, catalog), File.read!(&1)}
      )

    {:ok, layer} =
      Catalog.layer(files, %{
        "id" => "radio",
        "namespaces" => ["radio"],
        "distribution" => "public"
      })

    {:ok, snapshot} = Catalog.compose([layer])
    design = Path.join(root, "design.json") |> File.read!() |> Catalog.decode!()
    {:ok, compiled} = Design.compile(design, snapshot)

    {:ok, applied} =
      Design.instantiate(compiled, %{
        "schema_contract" => "operating_conditions.v1",
        "id" => "radio.day",
        "revision" => "1",
        "initial_state" => %{},
        "loads" => %{},
        "environment" => %{},
        "policy" => %{}
      })

    applied.hardware["payloads"]["transceiver"]
  end

  def inputs!(size \\ 16, count \\ 256) do
    {m, s} = ConstellationScaling.fleet_day_inputs!("mixed", size, count, 1, "all-day")
    radio = radio!()
    assets = Enum.map(m["assets"], &Map.put(&1, "payloads", %{"transceiver" => radio}))

    terminal =
      Application.app_dir(:orbital_mission_reference, "priv/transceiver/terminal.json")
      |> File.read!()
      |> Catalog.decode!()

    requests =
      Enum.with_index(m["requests"], fn r, i ->
        direction = if rem(i, 2) == 0, do: "receive", else: "transmit"

        %{
          r
          | "model" => "transceiver",
            "activity_type" => direction,
            "duration_s" => 20,
            "value" => 1 + rem(i, 5),
            "parameters" => Map.merge(terminal["common"], terminal[direction])
        }
      end)

    mission = %{m | "assets" => assets, "requests" => requests, "mission_id" => "transceiver_day"}

    study =
      s
      |> Map.put("study_id", "transceiver_day")
      |> Map.put("mission_manifest", "reference_transceiver.json")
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
          Map.new([{"service", 20}, {"standby", 20}, {"maneuver", 100}], fn {mode, load} ->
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
            "activity_modes" => Map.new(requests, &{&1["id"], "service"}),
            "rules" => Enum.filter(path["rules"], &(&1["id"] == "sun_axis"))
        }

        stop = m["epoch_s"] + m["duration_s"]

        contacts = [
          %{
            "contact_id" => "daily-playback",
            "starts_at_s" => stop - 300,
            "ends_at_s" => stop,
            "rate_bit_s" => 10_000_000,
            "efficiency" => 0.8,
            "source" => "Synthetic allocated playback"
          }
        ]

        recorder = %{
          "id" => "recorder",
          "model" => "data_storage",
          "configuration" => %{
            "capacity_bit" => 2_000_000_000,
            "initial_bit" => 700_000_000,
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
        |> put_in(["attitude", "assets", id, "pointing_configurations"], %{
          "transceiver" => pointing
        })
        |> put_in(["path_constraints", "assets", id], path)
        |> put_in(["resources", "assets", id], [battery, recorder])
      end)

    {mission, Map.put(study, "contact_plan", plan(mission))}
  end

  def plan(mission) do
    assets = Map.new(mission["assets"], &{&1["id"], %{"links" => 1, "handover_s" => 2}})
    requests = mission["requests"]

    terminals =
      Map.new(
        requests,
        &{&1["target"]["id"], %{"antennas" => 1, "setup_s" => 0, "teardown_s" => 0}}
      )

    demands =
      Map.new(requests, fn r ->
        {r["id"],
         %{
           "members" => [r["id"]],
           "assets" => Enum.sort(Map.keys(assets)),
           "starts_at_s" => r["starts_at_s"],
           "ends_at_s" => r["ends_at_s"],
           "priority" => r["value"],
           "direction" => r["parameters"]["direction"],
           "from_storage" => Map.get(r["parameters"], "from_storage", false),
           "min_session_s" => r["duration_s"],
           "max_session_s" => r["duration_s"],
           "min_gap_s" => 0,
           "kind" => "link_s",
           "amount" => r["duration_s"],
           "period_s" => trunc(r["ends_at_s"] - r["starts_at_s"])
         }}
      end)

    %{
      "assets" => assets,
      "terminals" => terminals,
      "demands" => demands,
      "sample_step_s" => 5,
      "retry_step_s" => 300,
      "max_retries" => 3
    }
  end

  def options(mission),
    do: Orbital.MissionReference.ImagingStudy.options(mission) |> Keyword.delete(:shared_demand)
end
