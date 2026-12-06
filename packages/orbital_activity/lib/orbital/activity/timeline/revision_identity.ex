defmodule Orbital.Activity.Timeline.RevisionIdentity do
  @moduledoc """
  Identity constants of a timeline revision (contract name, identity scheme, canonicalization).

  Split out of `Timeline.RevisionReplay` so the vocabulary model can name them without
  depending on the replay machinery.
  """

  @schema_contract "timeline_revision.v1"
  @identity_scheme "sha256_canonical_json"
  @canonicalization "timeline_revision_content.v1"

  def schema_contract, do: @schema_contract
  def identity_scheme, do: @identity_scheme
  def canonicalization, do: @canonicalization
end
