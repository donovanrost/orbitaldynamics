defmodule OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Metadata do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "anyOf" => [
               %{"required" => ["provider"]},
               %{"required" => ["adapter"]},
               %{"required" => ["adapter_version"]},
               %{"required" => ["external_id"]}
             ]
           },
           "then" => %{
             "anyOf" => [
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
             ]
           }
         }
       ]}
    ]

  field :adapter, :string
  field :adapter_version, :string
  field :captured_at, :string
  field :dropped_identityless_spacecraft_state_count, :integer
  field :dropped_invalid_identity_spacecraft_state_count, :integer
  field :external_id, :stable_id
  field :feedback_boundary, :string
  field :ingested_at, :string
  field :mission_state_id, :string

  field :provenance, :object do
    field :trust_boundary, :string
  end

  field :provider, :string
  field :received_at, :string
  field :snapshot_id, :string
  field :source, :string
  field :trust_boundary, :string
end
