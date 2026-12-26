defmodule Orbital.Artifact.Patterns do
  @moduledoc """
  Shared patterns for ECMA-262 and RE2. Compile with the PCRE option
  :dollar_endonly at runtime so a final newline cannot satisfy the anchor.
  """
  @end_of_string "$"

  def nonblank, do: ~S"[^\x09-\x0d ]"
  def parameter, do: "^[A-Za-z][A-Za-z0-9_.-]*$"

  # Catch common mistakes at declaration time. The external engines check the full corpus.
  def portable?(pattern) do
    not Regex.match?(~r/\\[AzZ1-9gksSdDwW]|\(\?(?:[=!>]|<[=!])|(?:[*+?]|\{\d+,?\d*\})\+/, pattern)
  end

  @doc "Reads a row schema and checks its tokens against the shared definitions."
  def read_schema!(path) do
    tokens = [
      Orbital.Artifact.StableIdValidation.pattern(),
      sha256("timeline_revision.sha256:"),
      sha256("timeline_transition_batch.sha256:")
    ]

    path |> File.read!() |> JSON.decode!() |> tap(&check_tokens!(&1, tokens))
  end

  defp check_tokens!(map, tokens) when is_map(map) do
    Enum.each(map, fn
      {key, pattern} when key in ["pattern", "x-stable-id-pattern"] and is_binary(pattern) ->
        unless pattern in tokens and portable?(pattern),
          do: raise(ArgumentError, "unknown row pattern: #{pattern}")

      {_, value} ->
        check_tokens!(value, tokens)
    end)
  end

  defp check_tokens!(list, tokens) when is_list(list),
    do: Enum.each(list, &check_tokens!(&1, tokens))

  defp check_tokens!(_, _), do: :ok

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
