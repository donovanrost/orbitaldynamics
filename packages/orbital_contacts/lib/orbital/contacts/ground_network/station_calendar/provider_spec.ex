defmodule Orbital.Contacts.GroundNetwork.StationCalendar.ProviderSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_calendar_provider.v1",
    family: "station_calendar_provider",
    version: 1,
    nested_contracts: [],
    schema_keywords: [
      {"anyOf",
       [
         %{"required" => ["trust_boundary"]},
         %{
           "properties" => %{
             "provenance" => %{
               "additionalProperties" => true,
               "properties" => %{"trust_boundary" => %{"type" => "string"}},
               "required" => ["trust_boundary"],
               "type" => "object"
             }
           },
           "required" => ["provenance"]
         }
       ]}
    ]

  schema_contract_field()
  field(:id, :stable_id, required: true)

  field(
    :entries,
    list_of(nested(Orbital.Contacts.GroundNetwork.StationCalendar.ProviderSpec.Entries)),
    required: true
  )

  field(:provider_id, :stable_id)
  field(:trust_boundary, :string)
  field(:provenance, :map)
  field(:assumptions, :map)

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.GroundNetwork.StationCalendar.Checks.semantics(
        [],
        path,
        artifact,
        "station_calendar_provider.v1"
      )
end
