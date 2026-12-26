defmodule Orbital.Artifact.Patterns do
  @moduledoc """
  Shared string patterns for specs and JSON Schema. A negative lookahead for
  any character enforces absolute end even in engines where $ allows a final LF.
  """
  @end_of_string "(?![\\s\\S])"
  @role "[a-z0-9][a-z0-9._-]*"
  @digest "[0-9a-f]{64}" <> @end_of_string

  def sha256, do: "^" <> @digest

  def sha256(prefix) do
    # PCRE's Regex.escape can emit identity escapes illegal in Unicode ECMAScript.
    unless is_binary(prefix) and Regex.match?(~r/\A[A-Za-z0-9_.:]+\z/, prefix),
      do: raise(ArgumentError, "invalid digest prefix")

    "^" <> String.replace(prefix, ".", "\\.") <> @digest
  end

  def dataset_role, do: "^" <> @role <> @end_of_string
  def dataset_ref, do: "^" <> @role <> "@sha256:" <> @digest
  def utc_suffix, do: "Z" <> @end_of_string

  def sha256?(value), do: is_binary(value) and Regex.match?(~r/\A[0-9a-f]{64}\z/, value)
end
