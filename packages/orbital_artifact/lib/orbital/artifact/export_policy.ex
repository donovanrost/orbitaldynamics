defmodule Orbital.Artifact.ExportPolicy do
  @moduledoc """
  Generic schema-export compatibility and identity policies.

  The policies are domain-free. The generated-identifier scopes an identity policy
  publishes are data supplied by the callers (each contract declares its own scopes).
  """

  @doc "The schema export compatibility policy."
  def compatibility_policy do
    %{
      "policy_version" => 1,
      "validation_mode" => "top_level_compatibility_export",
      "compatible_changes" => [
        "add_optional_fields",
        "add_optional_nested_contracts",
        "tighten_executable_semantic_validation_without_changing_exported_required_fields"
      ],
      "breaking_changes" => [
        "remove_required_fields",
        "change_required_field_type",
        "change_schema_contract_identifier",
        "change_schema_version_const",
        "change_required_field_semantics"
      ],
      "breaking_change_action" =>
        "mint a new schema_contract name or increment the artifact schema_version before publishing"
    }
  end

  @doc """
  Generated-identifier scopes published in the identity policy, in published order.

  Packages register a module with `all/0` returning scope maps under the `:generated_id_scopes`
  key of their application env (`env: [generated_id_scopes: [MyApp.IdentityScopes]]`); the
  lists of every loaded application are concatenated in application-name order.
  """
  @spec generated_id_scopes() :: [map()]
  def generated_id_scopes do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, :generated_id_scopes, []))
    |> Enum.uniq()
    |> Enum.filter(&Code.ensure_loaded?/1)
    |> Enum.flat_map(& &1.all())
  end

  @doc "The stable identity policy for the given identifier pattern and generated-id scopes."
  def identity_policy(stable_id_pattern, generated_id_scopes)
      when is_binary(stable_id_pattern) and is_list(generated_id_scopes) do
    %{
      "policy_version" => 1,
      "stable_id_pattern" => stable_id_pattern,
      "description" =>
        "Public artifact identifiers are non-empty machine identifiers without whitespace.",
      "compatible_changes" => [
        "add_optional_identifier_fields",
        "add_more_specific_semantic_source_metadata_without_changing_existing_ids"
      ],
      "semantic_invariants" => [
        "source_record_order_must_not_change_generated_identity",
        "semantic_source_identity_must_remain_stable_across_manifest_export",
        "scenario_and_activity_identity_must_not_depend_on_wall_clock_time"
      ],
      "generated_id_scopes" => generated_id_scopes,
      "breaking_changes" => [
        "change_existing_public_identifier_for_the_same_semantic_entity",
        "emit_blank_identifier",
        "emit_identifier_with_whitespace"
      ]
    }
  end
end
