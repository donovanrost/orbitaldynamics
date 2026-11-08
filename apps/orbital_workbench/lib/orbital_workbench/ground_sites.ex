defmodule OrbitalWorkbench.GroundSites do
  @moduledoc """
  Known commercial ground station sites a mission can choose from, shipped as a reviewed data
  file (`priv/catalog/ground_sites.json`) and read-only like the built-in parts.

  Each site records its provider, position, how precise that position is (`"site"` for the
  antenna farm itself, `"city"` when only the nearby town is published), the bands it supports
  with direction where documented, and the public sources for all of it. Unknown values stay
  null rather than guessed.

      %{"id", "provider", "name", "country", "latitude_deg", "longitude_deg", "altitude_m",
        "precision", "bands" => [%{"band", "uplink", "downlink"}], "status", "sources", "notes"}

  A mission station chosen from here copies the position and records `site_id`, so runs keep
  what they were planned with even if this file changes.
  """

  # Read at compile time: the file ships with the app, and editing it recompiles this module.
  # Its entries are checked by `check!/1` in the test suite.
  @source Path.expand("../../priv/catalog/ground_sites.json", __DIR__)
  @external_resource @source
  @sites @source
         |> File.read!()
         |> Jason.decode!()
         |> Enum.sort_by(&{&1["provider"], &1["name"]})

  @keys ~w(id provider name country latitude_deg longitude_deg altitude_m precision bands status sources notes)

  @doc "Every catalog site, sorted by provider then name."
  def list, do: @sites

  def get(id), do: Enum.find(list(), &(&1["id"] == id))

  @doc """
  Whether commands can be uplinked from a site: true if any band is documented as uplink,
  false if every band is documented as receive-only, nil when the direction isn't known.
  """
  def uplink?(%{"bands" => bands}) do
    cond do
      Enum.any?(bands, &(&1["uplink"] == true)) -> true
      bands != [] and Enum.all?(bands, &(&1["uplink"] == false)) -> false
      true -> nil
    end
  end

  @doc "Raises unless `site` has exactly the catalog's keys with usable values."
  def check!(s) do
    unless Enum.sort(Map.keys(s)) == Enum.sort(@keys) and is_binary(s["id"]) and
             is_binary(s["provider"]) and is_binary(s["name"]) and
             is_number(s["latitude_deg"]) and abs(s["latitude_deg"]) <= 90 and
             is_number(s["longitude_deg"]) and abs(s["longitude_deg"]) <= 180 and
             s["precision"] in ["site", "city"] and is_list(s["bands"]) and
             is_list(s["sources"]) and s["sources"] != [],
           do: raise(ArgumentError, "bad ground site entry: #{inspect(s["id"] || s)}")

    s
  end
end
