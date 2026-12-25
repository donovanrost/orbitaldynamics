defmodule Orbital.Evidence.ExternalTruth.StrictBundle do
  @moduledoc false
  @sha256_regex ~r/\A[0-9a-f]{64}\z/

  alias Orbital.Artifact.Dataset.Bundle

  def load(root, pin) do
    with {:ok, b} <- Bundle.load(root, pin),
         {:ok, config} <- parse_properties_strict(b.members["case.properties"]),
         {:ok, dependencies} <- parse_dependency_lock(b.members["dependencies.lock"]),
         {:ok, manifest} <- Bundle.decode_json_strict(Map.get(b.members, "case.json", "{}")),
         {:ok, reference} <- Bundle.decode_json_strict(b.members["reference-output.json"]) do
      {:ok,
       %{
         descriptor: b.descriptor,
         source_bytes: b.members,
         manifest: manifest,
         config: config,
         dependencies: dependencies,
         reference: reference
       }}
    end
  end

  def digest(bundle, name) do
    Enum.find(bundle.descriptor.members, &(&1["name"] == name))["sha256"]
  end

  @doc false
  def parse_properties_strict(bytes) when is_binary(bytes) do
    with {:ok, lines} <- non_empty_lines(bytes, :properties),
         {:ok, entries} <- parse_property_lines(lines),
         :ok <- reject_duplicate_values(entries, &elem(&1, 0), :duplicate_config_key) do
      {:ok, Map.new(entries)}
    end
  end

  def parse_properties_strict(_bytes),
    do: {:error, {:invalid_bundle, :invalid_config_bytes}}

  @doc false
  def parse_dependency_lock(bytes) when is_binary(bytes) do
    with {:ok, lines} <- non_empty_lines(bytes, :dependency_lock),
         {:ok, entries} <- parse_dependency_lines(lines),
         :ok <- reject_duplicate_values(entries, & &1.filename, :duplicate_dependency_filename),
         :ok <- reject_duplicate_values(entries, & &1.url, :duplicate_dependency_url) do
      {:ok, entries}
    end
  end

  def parse_dependency_lock(_bytes),
    do: {:error, {:invalid_bundle, :invalid_dependency_lock_bytes}}

  defp parse_property_lines(lines) do
    reduce_lines(lines, fn line, line_number ->
      case :binary.split(line, "=", [:global]) do
        [key, value] when key != "" and value != "" ->
          if key == String.trim(key) and value == String.trim(value) do
            {:ok, {key, value}}
          else
            {:error, {:invalid_bundle, {:config_whitespace, line_number}}}
          end

        _parts ->
          {:error, {:invalid_bundle, {:malformed_config_line, line_number}}}
      end
    end)
  end

  defp parse_dependency_lines(lines) do
    reduce_lines(lines, fn line, line_number ->
      case String.split(line, " ", trim: false) do
        [sha256, url, filename]
        when filename != "" and url != "" ->
          cond do
            not valid_sha256?(sha256) ->
              {:error, {:invalid_bundle, {:invalid_dependency_sha256, line_number}}}

            not String.starts_with?(url, "https://repo.maven.apache.org/maven2/") ->
              {:error, {:invalid_bundle, {:invalid_dependency_url, line_number}}}

            not safe_dependency_filename?(filename) ->
              {:error, {:invalid_bundle, {:invalid_dependency_filename, line_number}}}

            true ->
              {:ok, %{sha256: sha256, url: url, filename: filename}}
          end

        _parts ->
          {:error, {:invalid_bundle, {:malformed_dependency_line, line_number}}}
      end
    end)
  end

  defp reduce_lines(lines, parser) do
    lines
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {line, line_number}, {:ok, entries} ->
      case parser.(line, line_number) do
        {:ok, entry} -> {:cont, {:ok, [entry | entries]}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, _reason} = error -> error
    end
  end

  defp non_empty_lines(bytes, kind) do
    if String.valid?(bytes) do
      lines = String.split(bytes, "\n", trim: false)
      lines = if List.last(lines) == "", do: List.delete_at(lines, -1), else: lines

      cond do
        lines == [] ->
          {:error, {:invalid_bundle, {kind, :empty}}}

        Enum.any?(lines, &(&1 == "")) ->
          {:error, {:invalid_bundle, {kind, :blank_line}}}

        Enum.any?(lines, &String.ends_with?(&1, "\r")) ->
          {:error, {:invalid_bundle, {kind, :non_lf_line_ending}}}

        true ->
          {:ok, lines}
      end
    else
      {:error, {:invalid_bundle, {kind, :invalid_utf8}}}
    end
  end

  defp reject_duplicate_values(entries, key_fun, reason) do
    values = Enum.map(entries, key_fun)

    case Enum.find(Enum.frequencies(values), fn {_value, count} -> count > 1 end) do
      nil -> :ok
      {value, _count} -> {:error, {:invalid_bundle, {reason, value}}}
    end
  end

  defp safe_dependency_filename?(filename) do
    filename != "" and Path.basename(filename) == filename and
      not String.contains?(filename, ["/", "\\"])
  end

  defp valid_sha256?(value), do: is_binary(value) and Regex.match?(@sha256_regex, value)
end
