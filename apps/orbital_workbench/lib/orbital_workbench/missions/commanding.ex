defmodule OrbitalWorkbench.Missions.Commanding do
  @moduledoc """
  Uplink requirements for mission services. A mission document may carry

      "commanding" => %{"routing" => "direct", "lead_time_s" => 300, "minimum_contact_s" => 60}

  and each request may set `"needs_uplink"` (default true) and `"booked_at_s"` (absolute; blank
  means booked before the horizon starts). When the mission has ground stations, a run computes
  every spacecraft's passes over them first, then plans each service only after a pass that
  could carry its command:

    * the pass starts at or after the booking,
    * lasts at least `minimum_contact_s`,
    * reaches the serving spacecraft, and
    * ends at least `lead_time_s` before the service starts.

  Routing is how a command reaches the serving spacecraft. Only `"direct"` exists: an uplink
  to that spacecraft itself. Relayed delivery over crosslinks would be another routing that
  changes which passes are eligible and when the command is on board.

  Passes over a station with `"uplink" => false` (receive-only) never carry commands.

  Whether a spacecraft can keep serving during a pass is a property of its design
  (`assembly.bus.serve_during_uplink`, default true). Designs that can't have every allocated
  pass block their service, which is conservative: passes that carry nothing block too.
  """
  alias OrbitalDynamics.MissionAnalysis.Scheduling.CommandDelivery

  @routings ~w(direct)

  def routings, do: @routings

  @doc "Settings for a new mission. Examples, not any operator's requirement."
  def defaults, do: %{"routing" => "direct", "lead_time_s" => 300, "minimum_contact_s" => 60}

  def needs_uplink?(request), do: request["needs_uplink"] != false

  @doc "Whether a run of `doc` gates services on uplink: commanding is on and there are stations."
  def applies?(doc),
    do:
      is_map(doc["commanding"]) and (doc["stations"] || []) != [] and
        Enum.any?(doc["requests"] || [], &needs_uplink?/1)

  @doc "Structural checks for the commanding block and the request fields, or nil when they pass."
  def problem(doc) do
    c = doc["commanding"]
    requests = doc["requests"] || []

    cond do
      c != nil and not is_map(c) ->
        "Commanding settings must be an object."

      is_map(c) and c["routing"] not in @routings ->
        "Commands can only be delivered directly from a ground station for now."

      is_map(c) and not (is_number(c["lead_time_s"]) and c["lead_time_s"] >= 0) ->
        "The command lead time must be zero or more."

      is_map(c) and not (is_number(c["minimum_contact_s"]) and c["minimum_contact_s"] > 0) ->
        "The minimum pass length must be longer than zero."

      (r = Enum.find(requests, &(&1["needs_uplink"] not in [nil, true, false]))) != nil ->
        "Request #{r["id"]}'s uplink setting must be on or off."

      (r = Enum.find(requests, &(not booked?(&1)))) != nil ->
        "Request #{r["id"]} must be booked before its window closes."

      true ->
        nil
    end
  end

  defp booked?(r),
    do:
      r["booked_at_s"] == nil or
        (is_number(r["booked_at_s"]) and is_number(r["ends_at_s"]) and
           r["booked_at_s"] < r["ends_at_s"])

  @doc """
  The library's `command_delivery` configuration for run `inputs`, from the computed station
  `windows` (see `OrbitalWorkbench.Events.StationContacts.windows/2`).
  """
  def delivery(inputs, windows) do
    doc = inputs["document"]
    c = doc["commanding"]

    # Receive-only stations still count for coverage, but can't carry commands.
    receive_only =
      for st <- inputs["stations"] || [], st["uplink"] == false, into: MapSet.new(), do: st["id"]

    windows = Enum.reject(windows, &MapSet.member?(receive_only, &1.station))

    if length(windows) > CommandDelivery.max_contacts() do
      {:error,
       "This mission has #{length(windows)} ground station passes; uplink planning handles at most " <>
         "#{CommandDelivery.max_contacts()}. Shorten the horizon or use fewer stations."}
    else
      contacts =
        windows
        |> Enum.with_index(1)
        |> Enum.map(fn {w, n} ->
          %{
            "id" => "pass-#{n}",
            "type" => "command",
            "scenario_id" => w.asset,
            "ground_station_id" => w.station,
            "starts_at_s" => w.start,
            "ends_at_s" => w.end,
            "source_window_id" => "#{w.asset}@#{w.station}",
            "score" => 1
          }
        end)

      planned = Map.new(inputs["mission"]["requests"], &{&1["id"], &1})

      requirements =
        for r <- doc["requests"], needs_uplink?(r) do
          m = planned[r["id"]]
          deadline = m["ends_at_s"] - m["duration_s"] - c["lead_time_s"]
          booked = r["booked_at_s"]

          %{
            "request_id" => r["id"],
            "minimum_contact_duration_s" => c["minimum_contact_s"],
            "lead_time_s" => c["lead_time_s"],
            "deadline_s" => deadline,
            "contact_ids" =>
              for(
                x <- contacts,
                (booked == nil or x["starts_at_s"] >= booked) and x["ends_at_s"] <= deadline,
                do: x["id"]
              )
          }
        end

      designs = inputs["designs"] || %{}

      blocking =
        for a <- inputs["fleet_assets"] || [],
            get_in(designs, [a["design_id"], "assembly", "bus", "serve_during_uplink"]) == false,
            do: a["id"]

      {:ok,
       %{
         "time_scale" => "utc",
         "source_id" => "workbench_station_contacts",
         "contacts" => contacts,
         "station_calendar" => [],
         "requirements" => requirements,
         "receipts" => [],
         "service_blocking_asset_ids" => blocking
       }}
    end
  end

  @doc "The library scheduling configuration that carries `delivery`."
  def scheduling(delivery),
    do: %{"strategy" => "greedy", "max_trials" => 1, "command_delivery" => delivery}

  @doc """
  What the browser needs to explain uplinks: settings, each pass with its allocation, and each
  requirement without its (long) contact list.
  """
  def summary(inputs, delivery) do
    doc = inputs["document"]
    booked = Map.new(doc["requests"], &{&1["id"], &1["booked_at_s"]})
    rows = CommandDelivery.allocation(delivery).report["contact_allocation"]["rows"]

    %{
      "settings" => doc["commanding"],
      "blocking_asset_ids" => delivery["service_blocking_asset_ids"],
      "passes" =>
        Enum.map(rows, fn r ->
          %{
            "id" => r["contact_id"],
            "asset" => r["scenario_id"],
            "station" => r["ground_station_id"],
            "start" => r["starts_at_s"],
            "end" => r["ends_at_s"],
            "status" => r["allocation_status"],
            "conflict" =>
              if(r["conflicting_contact_id"] == :null, do: nil, else: r["conflicting_contact_id"])
          }
        end),
      "requirements" =>
        Enum.map(delivery["requirements"], fn r ->
          %{
            "request_id" => r["request_id"],
            "booked_at_s" => booked[r["request_id"]],
            "deadline_s" => r["deadline_s"],
            "lead_time_s" => r["lead_time_s"],
            "minimum_contact_s" => r["minimum_contact_duration_s"]
          }
        end)
    }
  end
end
