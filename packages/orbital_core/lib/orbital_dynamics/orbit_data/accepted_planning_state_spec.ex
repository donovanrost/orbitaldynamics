defmodule OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec do
  @moduledoc """
  `accepted_planning_state.v1`: the accepted planning snapshot `OrbitalDynamics.OrbitData`
  produces. The spacecraft state and maneuver delta rows are nested specs.
  """

  use OrbitalDynamics.Artifact.Spec,
    contract: "accepted_planning_state.v1",
    family: "accepted_planning_state",
    version: 1,
    nested_contracts: ["spacecraft_state_estimate.v1", "maneuver_execution_delta.v1"],
    schema_keywords: [
      allOf: [
        %{
          "if" => %{
            "properties" => %{
              "provenance" => %{
                "type" => "object",
                "anyOf" =>
                  for(
                    field <- ~w(input_format import_adapter provider adapter adapter_version),
                    do: %{"required" => [field]}
                  )
              }
            }
          },
          "then" => %{
            "properties" => %{
              "provenance" => %{
                "type" => "object",
                "required" => ["trust_boundary"],
                "properties" => %{"trust_boundary" => %{"type" => "string"}},
                "additionalProperties" => true
              }
            }
          }
        }
      ]
    ]

  alias OrbitalDynamics.OrbitData.{
    ManeuverExecutionDeltaSpec,
    SpacecraftStateEstimateSpec,
    TrustBoundary
  }

  @import_context_fields ~w(input_format import_adapter provider adapter adapter_version)

  schema_version_field()
  artifact_type_field()
  field :snapshot_id, :stable_id, required: true
  field :accepted_at, :string, required: true
  field :spacecraft_states, list_of(nested(SpacecraftStateEstimateSpec)), required: true
  field :source, :map, required: true
  field :quality, :map, required: true
  field :provenance, :map, required: true
  field :maneuver_execution_deltas, list_of(nested(ManeuverExecutionDeltaSpec))

  @doc false
  def semantic_checks(artifact, path) do
    import_trust_boundary_issues(artifact, path) ++ state_count_issues(artifact, path)
  end

  # Import provenance (an adapter or provider) must name its trust boundary.
  defp import_trust_boundary_issues(%{"provenance" => provenance}, path) do
    imported? = Enum.any?(@import_context_fields, &TrustBoundary.present?(provenance[&1]))

    if imported? and not TrustBoundary.present?(provenance["trust_boundary"]),
      do: [
        issue(
          path <> ".provenance.trust_boundary",
          "accepted_planning_state.v1 import provenance requires trust_boundary"
        )
      ],
      else: []
  end

  # The recorded state_estimate_count must match the rows, when it is present.
  defp state_count_issues(%{"provenance" => provenance, "spacecraft_states" => rows}, path) do
    expected = Enum.count(rows, &is_map/1)

    if Map.has_key?(provenance, "state_estimate_count") and
         provenance["state_estimate_count"] != expected,
       do: [
         issue(
           path <> ".provenance.state_estimate_count",
           "must equal row-derived spacecraft state count"
         )
       ],
       else: []
  end
end
