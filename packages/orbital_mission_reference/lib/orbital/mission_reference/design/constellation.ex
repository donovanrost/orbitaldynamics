defmodule Orbital.MissionReference.Design.Constellation do
  @moduledoc "Resolve a reference mission's Earth J2000 constellation and its generation evidence."
  alias Orbital.Artifact.Encoding

  def expand!(design, size, m) when is_map(design) do
    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    {:ok, env} = CachedEnvironment.at(Orbital.Foundation.Epoch.new!(m["epoch_s"], :utc), dataset)

    alias Orbital.Astro.Constellation
    expansion = Constellation.expand!(design, env.sun_direction, m["solar_year_s"])
    slots = Constellation.prefix!(expansion, size)
    {states, digest} = Constellation.states(expansion, slots)
    members = Enum.zip_with(slots, states, &Map.put(&1, "initial_state", &2))

    {members,
     Map.merge(expansion.evidence, %{
       "design" => design,
       "design_sha256" => Encoding.content_digest(design),
       "epoch_s" => m["epoch_s"],
       "frame" => "earth_inertial_j2000",
       "epoch_scale" => "utc",
       "state_type" => "osculating_cartesian",
       "solar_year_s" => m["solar_year_s"],
       "sun_direction" => env.sun_direction,
       "ltan_rule" => "apparent Sun right ascension at epoch",
       "subset_size" => length(slots),
       "members" => slots,
       "state_sha256" => digest
     })}
  end

  def resolve!(%{"constellation" => %{"shells" => _} = design} = mission) do
    {members, provenance} = expand!(design, length(mission["assets"]), mission)

    assets =
      Enum.zip_with(mission["assets"], members, fn asset, member ->
        if Enum.any?(
             ~w(altitude_km local_time_ascending_node_h initial_argument_of_latitude_deg initial_state),
             &Map.has_key?(asset, &1)
           ),
           do: raise(ArgumentError, "constellation design overlaps asset orbit")

        Map.put(asset, "initial_state", member["initial_state"])
      end)

    %{mission | "constellation" => provenance, "assets" => assets}
  end

  def resolve!(%{"constellation" => %{"design" => design} = provenance} = mission) do
    {members, expected} = expand!(design, length(mission["assets"]), mission)

    unless expected == provenance and
             Enum.zip_reduce(members, mission["assets"], true, fn member, asset, match ->
               match and member["initial_state"] == asset["initial_state"]
             end),
           do: raise(ArgumentError, "constellation provenance differs from mission inputs")

    mission
  end

  def resolve!(%{"constellation" => _}),
    do: raise(ArgumentError, "expected a constellation design or its resolved provenance")

  def resolve!(mission), do: mission
end
