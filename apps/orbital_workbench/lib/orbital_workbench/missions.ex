defmodule OrbitalWorkbench.Missions do
  @moduledoc """
  Missions authored in the workbench. A mission study stores a document rather than a library
  manifest; the document refers to designs by id and is compiled against their current parts
  when a run starts, so every run captures exactly what it was planned with.

      %{
        "format" => "workbench_mission.v1",
        "mission_id", "epoch_s", "duration_s", "sample_step_s",
        "fidelity" => "geometric" | "detailed",
        "fleet" => [%{"id", "design_id", "count", "altitude_km", "ltan_h", "phase_deg", "spacing_deg"}],
        "targets" => [%{"id", "name", "latitude_deg", "longitude_deg", "altitude_km", "minimum_elevation_deg"}],
        "requests" => [%{"id", "model", "target", "starts_at_s", "ends_at_s", "duration_s", "value", "parameters"}],
        "exclusion_regions" => [%{"id", "latitude_deg", "longitude_deg", "radius_km"}],
        "stations" => [%{"id", "name", "latitude_deg", "longitude_deg", "altitude_km", "minimum_elevation_deg",
                         "site_id" (catalog site it came from, optional), "uplink" (true | false | nil)}],
        "commanding" => %{"routing", "lead_time_s", "minimum_contact_s"} | nil
      }

  Stations are optional. Each run finds every spacecraft's contact windows with each station.
  A station with `"uplink" => false` can't transmit, so it counts for coverage but never carries
  commands; nil means unknown and is treated as able to uplink. See `OrbitalWorkbench.GroundSites`
  for the catalog stations are usually chosen from.
  With commanding on and at least one station, services wait for a pass that can carry their
  command; requests may set `needs_uplink` and `booked_at_s`. See `Missions.Commanding`.

  Geometric fidelity checks orbit and lighting geometry against fixed energy budgets. Detailed
  fidelity also plans attitude slews and checks battery, wheel momentum and temperature from
  each design's parts.
  """
  alias OrbitalWorkbench.{Repo, Workbench, Catalog}
  alias OrbitalWorkbench.Workbench.{Study, Spacecraft}
  alias OrbitalWorkbench.Missions.{Compiler, Commanding}
  alias Orbital.MissionReference.ReferenceMission

  @format "workbench_mission.v1"
  @fidelities ~w(geometric detailed)
  @max_assets 100
  @max_requests 100
  @max_stations 50

  # ---------- documents ----------

  @doc "A one-spacecraft, one-request starting document for `design`."
  def new_document(%Spacecraft{} = design) do
    payloads = design.configuration["payloads"] || %{}

    tpl =
      if payloads["imaging"] && !payloads["illumination"] do
        :orbital_mission_reference
        |> Application.app_dir("priv/studies/reference_imaging.json")
        |> Orbital.MissionReference.ReferenceMission.load!()
      else
        Workbench.template("reference_illumination")
      end

    [req] = tpl["requests"]
    c = hd(tpl["assets"])

    %{
      "format" => @format,
      "mission_id" => "mission_#{System.unique_integer([:positive])}",
      "epoch_s" => tpl["epoch_s"],
      "duration_s" => tpl["duration_s"],
      "sample_step_s" => tpl["sample_step_s"],
      "fidelity" => default_fidelity(design),
      "fleet" => [
        %{
          "id" => slug(design.name),
          "design_id" => design.id,
          "count" => 1,
          "altitude_km" => c["altitude_km"],
          "ltan_h" => c["local_time_ascending_node_h"],
          "operating_conditions" => OrbitalWorkbench.Missions.Conditions.defaults(),
          "phase_deg" => c["initial_argument_of_latitude_deg"] || 0
        }
      ],
      "targets" => [target_from(req["target"])],
      "requests" => [request_from(req, req["target"]["id"])],
      "exclusion_regions" => [],
      "stations" => [],
      "commanding" => Commanding.defaults()
    }
  end

  @doc """
  Converts a library manifest (an illumination study's mission) into a document whose every
  spacecraft uses `design_id`. Each asset keeps its own orbit as a one-spacecraft fleet group.
  """
  def from_manifest(manifest, design_id) do
    targets =
      manifest["requests"]
      |> Enum.map(& &1["target"])
      |> Enum.uniq_by(& &1["id"])
      |> Enum.map(&target_from/1)

    %{
      "format" => @format,
      "mission_id" => manifest["mission_id"],
      "epoch_s" => manifest["epoch_s"],
      "duration_s" => manifest["duration_s"],
      "sample_step_s" => manifest["sample_step_s"],
      "asset_separation_s" => manifest["asset_separation_s"] || 0,
      "fidelity" => "geometric",
      "fleet" =>
        Enum.map(manifest["assets"], fn a ->
          %{
            "id" => a["id"],
            "design_id" => design_id,
            "count" => 1,
            "altitude_km" => a["altitude_km"],
            "ltan_h" => a["local_time_ascending_node_h"],
            "operating_conditions" =>
              Map.merge(
                OrbitalWorkbench.Missions.Conditions.defaults(),
                Map.take(
                  get_in(a, ["payloads", "illumination"]) || %{},
                  ~w(solar_irradiance_w_m2 atmospheric_transmission solar_angular_diameter_deg)
                )
              ),
            "phase_deg" => a["initial_argument_of_latitude_deg"] || 0
          }
        end),
      "targets" => targets,
      "requests" => Enum.map(manifest["requests"], &request_from(&1, &1["target"]["id"])),
      "exclusion_regions" => [],
      "stations" => [],
      "commanding" => Commanding.defaults()
    }
  end

  @doc "Parts-built designs with a rank-three wheel array plan in detail by default; others geometrically."
  def default_fidelity(%Spacecraft{} = design) do
    case Compiler.agility(%{spacecraft: design, compiled: Catalog.compile(design)}) do
      {:ok, _} -> "detailed"
      _ -> "geometric"
    end
  end

  # ---------- validation and compilation ----------

  @doc "Structural checks with messages a planner can act on. The library validates the rest."
  def validate(doc) when is_map(doc) do
    fleet = list(doc["fleet"])
    targets = list(doc["targets"])
    requests = list(doc["requests"])
    stations = list(doc["stations"])
    target_ids = MapSet.new(targets, & &1["id"])

    asset_count =
      fleet |> Enum.map(&(&1["count"] || 1)) |> Enum.filter(&is_integer/1) |> Enum.sum()

    cond do
      doc["format"] != @format ->
        {:error, "This isn't a workbench mission document."}

      doc["fidelity"] not in @fidelities ->
        {:error, "Fidelity must be geometric or detailed."}

      not positive?(doc["duration_s"]) ->
        {:error, "The planning horizon must be longer than zero."}

      not positive?(doc["sample_step_s"]) ->
        {:error, "The sample step must be longer than zero."}

      fleet == [] ->
        {:error, "Add at least one spacecraft to the fleet."}

      Enum.any?(fleet, &(not (is_integer(&1["count"] || 1) and (&1["count"] || 1) >= 1))) ->
        {:error, "Each fleet group needs at least one spacecraft."}

      asset_count > @max_assets ->
        {:error,
         "A mission can have at most #{@max_assets} spacecraft; this one has #{asset_count}."}

      Enum.any?(fleet, &(not is_binary(&1["design_id"]))) ->
        {:error, "Each fleet group needs a design."}

      duplicate_ids?(fleet) ->
        {:error, "Fleet group names must be unique."}

      duplicate_ids?(targets) ->
        {:error, "Target names must be unique."}

      duplicate_ids?(requests) ->
        {:error, "Request names must be unique."}

      requests == [] ->
        {:error, "Add at least one request."}

      length(requests) > @max_requests ->
        {:error, "A mission can have at most #{@max_requests} requests."}

      (r = Enum.find(requests, &(not MapSet.member?(target_ids, &1["target"])))) != nil ->
        {:error, "Request #{r["id"]} points at a target that isn't in this mission."}

      (r = Enum.find(requests, &(not window?(&1)))) != nil ->
        {:error, "Request #{r["id"]} needs a window that is at least as long as its service."}

      length(stations) > @max_stations ->
        {:error, "A mission can have at most #{@max_stations} ground stations."}

      duplicate_ids?(stations) ->
        {:error, "Ground station names must be unique."}

      (s = Enum.find(stations, &(not site?(&1)))) != nil ->
        {:error,
         "Ground station #{s["id"]} needs a latitude within ±90°, a longitude within ±180°, a minimum elevation within ±90° and an uplink setting that is on, off or unknown."}

      (r = Enum.find(requests, &(not in_horizon?(&1, doc)))) != nil ->
        {:error,
         "Request #{r["id"]}'s window must open within the planning horizon and leave room for its service before the horizon ends."}

      (problem = Commanding.problem(doc)) != nil ->
        {:error, problem}

      true ->
        :ok
    end
  end

  def validate(_), do: {:error, "A mission document must be an object."}

  @doc "Validates and compiles `doc` against the designs' current parts, then checks the manifest with the library."
  def compile(doc) do
    with :ok <- validate(doc),
         designs = designs_for(doc),
         {:ok, compiled} <- Compiler.compile(doc, designs) do
      ReferenceMission.prepare!(compiled["mission"])
      {:ok, Map.put(compiled, "designs", snapshots(designs))}
    end
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
  end

  defp designs_for(doc) do
    ids = doc["fleet"] |> Enum.map(& &1["design_id"]) |> Enum.uniq()

    parts = Catalog.components_map()

    for id <- ids, craft = get_design(id), into: %{} do
      {id,
       %{
         spacecraft: craft,
         parts: parts,
         compiled: if(craft.assembly, do: Catalog.compile(craft, parts))
       }}
    end
  end

  defp get_design(id) do
    Repo.get(Spacecraft, id)
  rescue
    Ecto.Query.CastError -> nil
  end

  # What each design looked like when compiled, so a run can be explained after parts change.
  defp snapshots(designs) do
    Map.new(designs, fn {id, d} ->
      {id,
       %{
         "name" => d.spacecraft.name,
         "updated_at" => DateTime.to_iso8601(d.spacecraft.updated_at),
         "configuration" =>
           OrbitalWorkbench.Missions.Conditions.hardware(
             Catalog.current_asset(d.spacecraft, d.compiled)
           ),
         "assembly" => d.spacecraft.assembly,
         "compiled" => d.compiled
       }}
    end)
  end

  # ---------- studies ----------

  @doc "Creates a mission study for one design, or from a document when one is given."
  def create_study(params) do
    with {:ok, doc} <- initial_document(params),
         do: save(%Study{}, params["name"] || "New mission", doc)
  end

  @doc "Replaces a mission study's document. Existing runs keep their captured inputs."
  def update_document(study, doc, name \\ nil)

  def update_document(%Study{kind: "mission"} = study, doc, name),
    do: save(study, name || study.name, doc)

  def update_document(_, _, _), do: {:error, "Only mission studies have an editable document."}

  @doc "Run inputs for a mission study, compiled against the designs as they are now."
  def run_inputs(%Study{kind: "mission", configuration: %{"document" => doc}}) do
    with {:ok, compiled} <- compile(doc) do
      {:ok,
       %{
         "document" => doc,
         "mission" => compiled["mission"],
         "planning" => compiled["planning"],
         "designs" => compiled["designs"],
         "design_provenance" => compiled["design_provenance"],
         "fleet_assets" => compiled["assets"],
         "stations" => Enum.map(doc["stations"] || [], &with_uplink_basis/1)
       }}
    end
  end

  # Planning treats a station whose uplink isn't documented as able to uplink. The run records
  # that it was an assumption, so results that depend on it can say so.
  defp with_uplink_basis(station) do
    basis =
      case station["uplink"] do
        true -> "can_uplink"
        false -> "receive_only"
        _ -> "assumed_can_uplink"
      end

    Map.put(station, "uplink_basis", basis)
  end

  @doc "Turns an illumination study into a mission study that uses `design_id` for its spacecraft."
  def convert_study(
        %Study{kind: "illumination", configuration: %{"mission" => manifest}} = study,
        design_id
      ) do
    doc = from_manifest(manifest, design_id)
    save(study, study.name, doc)
  end

  def convert_study(_, _), do: {:error, "Only illumination studies can be converted."}

  defp initial_document(%{"document" => doc}) when is_map(doc), do: {:ok, doc}

  defp initial_document(%{"design_id" => id}) do
    case get_design(id) do
      nil -> {:error, "That design doesn't exist."}
      craft -> {:ok, new_document(craft)}
    end
  end

  defp initial_document(_), do: {:error, "Choose a design for the new mission."}

  defp save(study, name, doc) do
    with {:ok, compiled} <- compile(doc) do
      study
      |> Study.changeset(%{
        name: name,
        kind: "mission",
        configuration: %{"document" => doc, "mission" => compiled["mission"]}
      })
      |> Repo.insert_or_update()
    end
  end

  # ---------- helpers ----------

  defp target_from(t) do
    %{
      "id" => t["id"],
      "name" => t["name"] || t["id"],
      "latitude_deg" => t["latitude_deg"],
      "longitude_deg" => t["longitude_deg"],
      "altitude_km" => t["altitude_km"] || 0,
      "minimum_elevation_deg" => t["minimum_elevation_deg"] || 10
    }
  end

  defp request_from(r, target_id) do
    %{
      "id" => r["id"],
      "model" => r["model"],
      "activity_type" => r["activity_type"] || r["model"],
      "target" => target_id,
      "starts_at_s" => r["starts_at_s"],
      "ends_at_s" => r["ends_at_s"],
      "duration_s" => r["duration_s"],
      "value" => r["value"] || 10,
      "parameters" => r["parameters"],
      "resource_costs" => r["resource_costs"] || %{}
    }
  end

  defp slug(name) do
    case name
         |> String.split(" ·")
         |> hd()
         |> String.downcase()
         |> String.replace(~r/[^a-z0-9]+/, "-")
         |> String.trim("-") do
      "" -> "spacecraft"
      s -> s
    end
  end

  defp list(x) when is_list(x), do: x
  defp list(_), do: []
  defp positive?(x), do: is_number(x) and x > 0
  defp duplicate_ids?(xs), do: length(Enum.uniq_by(xs, & &1["id"])) != length(xs)

  defp site?(s) do
    is_binary(s["id"]) and s["id"] != "" and in_range?(s["latitude_deg"], 90) and
      in_range?(s["longitude_deg"], 180) and in_range?(s["minimum_elevation_deg"] || 5, 90) and
      is_number(s["altitude_km"] || 0) and s["uplink"] in [nil, true, false] and
      (s["site_id"] == nil or is_binary(s["site_id"]))
  end

  defp in_range?(x, limit), do: is_number(x) and x >= -limit and x <= limit

  # The compiler clips a window to the horizon, so what's left must still fit the service.
  defp in_horizon?(r, doc) do
    horizon_end = doc["epoch_s"] + doc["duration_s"]

    r["starts_at_s"] >= doc["epoch_s"] and
      min(r["ends_at_s"], horizon_end) - r["starts_at_s"] >= r["duration_s"]
  end

  defp window?(r),
    do:
      Enum.all?(~w(starts_at_s ends_at_s duration_s), &is_number(r[&1])) and
        r["duration_s"] > 0 and r["ends_at_s"] - r["starts_at_s"] >= r["duration_s"]
end
