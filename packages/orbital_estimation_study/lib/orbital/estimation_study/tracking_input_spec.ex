defmodule Orbital.EstimationStudy.TrackingInputSpec do
  @moduledoc "Pinned or embedded tracking data with participant declarations."
  alias Orbital.Artifact.{Patterns, Spec}
  alias Orbital.Ccsds.Tdm

  use Orbital.Artifact.Spec,
    contract: "tracking_input.v1",
    family: "tracking_input",
    version: 1,
    closed: true,
    semantic_checks: :after_primitives

  schema_contract_field()
  field(:spacecraft, :string, required: true, pattern: Patterns.nonblank())
  field(:time_system, enum({Orbital.Ccsds.Epoch, :instant_scales, []}), required: true)
  field(:producer, :string, required: true, pattern: Patterns.nonblank())
  field(:trust_boundary, :string, required: true, pattern: Patterns.nonblank())
  field(:two_way_scaling, enum(["half", "round_trip"]))

  field :stations, list_of({:object, [], closed: true}), required: true, min: 1 do
    field(:participant, :string, required: true, pattern: Patterns.nonblank())
    field(:station_id, :stable_id, required: true)
    field(:latitude_deg, :number, required: true, min: -90, max: 90)
    field(:longitude_deg, :number, required: true, min: -180, max: 180)
    field(:altitude_km, :number, required: true)
    field(:minimum_elevation_deg, :number, min: -90, max: 90)
  end

  field :tdm, :object,
    required: true,
    closed: true,
    schema: %{
      "oneOf" => [
        %{"required" => ["ref", "sha256"], "not" => %{"required" => ["content"]}},
        %{"required" => ["content"], "not" => %{"required" => ["ref"]}}
      ]
    } do
    field(:ref, :stable_id)
    field(:content, :string, min: 1)
    field(:format, enum(["kvn", "xml"]))
    field(:sha256, :string, pattern: Patterns.sha256())
  end

  def semantic_checks(input, path) do
    tdm = input["tdm"]

    cond do
      input["two_way_scaling"] in [nil, :null] and Map.has_key?(input, "two_way_scaling") ->
        [Spec.issue(path <> ".two_way_scaling", "must be a scaling convention")]

      invalid = Enum.find(Map.keys(tdm), &(tdm[&1] in [nil, :null])) ->
        [Spec.issue(path <> ".tdm." <> invalid, "must be a string")]

      Map.has_key?(tdm, "ref") == Map.has_key?(tdm, "content") ->
        [Spec.issue(path <> ".tdm", "supply exactly one of ref and content")]

      tdm["ref"] && !tdm["sha256"] ->
        [Spec.issue(path <> ".tdm.sha256", "required for references")]

      true ->
        unique_sites(input, path)
    end
  end

  defp unique_sites(input, path) do
    Enum.with_index(input["stations"])
    |> Enum.reduce_while(
      {MapSet.new([Tdm.participant_key(input["spacecraft"])]), MapSet.new()},
      fn {s, i}, {names, ids} ->
        key = Tdm.participant_key(s["participant"])

        cond do
          Map.get(s, "minimum_elevation_deg", 0) in [nil, :null] ->
            {:halt,
             [Spec.issue("#{path}.stations[#{i}].minimum_elevation_deg", "must be a number")]}

          MapSet.member?(names, key) ->
            {:halt, [Spec.issue("#{path}.stations[#{i}].participant", "ambiguous participant")]}

          MapSet.member?(ids, s["station_id"]) ->
            {:halt, [Spec.issue("#{path}.stations[#{i}].station_id", "duplicate station")]}

          true ->
            {:cont, {MapSet.put(names, key), MapSet.put(ids, s["station_id"])}}
        end
      end
    )
    |> case do
      {_, _} -> []
      issues -> issues
    end
  end
end
