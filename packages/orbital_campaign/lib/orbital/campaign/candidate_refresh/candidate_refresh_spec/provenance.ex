defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.Provenance do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :input_source, :string, required: true, const: "caller_supplied"
  field :validation, :string, required: true, const: "deterministic_no_wall_clock"
  field :operation, enum(["constructor", "policy_boundary"]), required: true
  field :authority_context_mode_supplied, :boolean, required: true
  field :authority_context_supplied, :boolean, required: true
  field :provided_authority_context, :map
  field :provided_authority_context_mode, :map
  field :provided_options, :map
end
