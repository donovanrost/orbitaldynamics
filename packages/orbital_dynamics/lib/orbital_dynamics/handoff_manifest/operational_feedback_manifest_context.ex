defmodule OrbitalDynamics.HandoffManifest.OperationalFeedbackManifestContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.HandoffManifest.JsonNormalization
  import JsonNormalization, only: [stringify_keys: 1, encode_json_value: 1]

  def build(%{} = provenance) do
    %{
      "operational_feedback_trust_boundary_status" =>
        operational_feedback_trust_boundary_status(provenance),
      "operational_feedback_trust_boundary" => operational_feedback_trust_boundary(provenance),
      "operational_feedback_trust_boundaries" =>
        operational_feedback_trust_boundaries(provenance),
      "operational_feedback_field_trust_boundaries" =>
        operational_feedback_field_trust_boundaries(provenance),
      "operational_feedback_input_keys" => provenance["input_keys"],
      "source_operational_feedback" => provenance["source_operational_feedback"],
      "source_operational_feedback_provenance" => provenance
    }
    |> Encoding.compact_map()
  end

  def build(_provenance), do: %{}

  defp operational_feedback_trust_boundary_status(%{"sources" => sources})
       when is_list(sources) do
    statuses =
      sources
      |> Enum.map(&stringify_keys/1)
      |> Enum.map(& &1["trust_boundary_status"])
      |> Enum.reject(&is_nil/1)

    cond do
      "missing" in statuses ->
        "missing"

      operational_feedback_trust_boundaries(%{"sources" => sources}) != [] ->
        "declared"

      "declared" in statuses ->
        "declared"

      true ->
        nil
    end
  end

  defp operational_feedback_trust_boundary_status(_provenance), do: nil

  defp operational_feedback_trust_boundary(%{} = provenance) do
    provenance
    |> operational_feedback_trust_boundaries()
    |> case do
      [boundary] -> boundary
      _boundaries -> nil
    end
  end

  defp operational_feedback_trust_boundaries(%{} = provenance) do
    provenance = stringify_keys(provenance)

    direct_boundaries = [
      provenance["trust_boundary"],
      provenance["trust_boundaries"]
    ]

    source_boundaries =
      provenance
      |> Map.get("sources", [])
      |> List.wrap()
      |> Enum.flat_map(fn
        %{} = source ->
          source = stringify_keys(source)

          [
            source["trust_boundary"],
            source["trust_boundaries"]
          ]

        _source ->
          []
      end)

    (direct_boundaries ++ source_boundaries)
    |> List.flatten()
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp operational_feedback_field_trust_boundaries(%{} = provenance) do
    provenance
    |> stringify_keys()
    |> Map.get("sources", [])
    |> List.wrap()
    |> Enum.reduce(%{}, fn
      %{} = source, field_boundaries ->
        source = stringify_keys(source)

        field_boundaries
        |> merge_feedback_field_trust_boundaries(source["feedback_trust_boundaries"])
        |> merge_feedback_field_trust_boundaries(
          get_in(source, ["source_operational_feedback_provenance", "feedback_trust_boundaries"])
        )

      _source, field_boundaries ->
        field_boundaries
    end)
    |> case do
      boundaries when boundaries == %{} -> nil
      boundaries -> boundaries
    end
  end

  defp merge_feedback_field_trust_boundaries(field_boundaries, %{} = incoming) do
    incoming
    |> stringify_keys()
    |> Enum.reduce(field_boundaries, fn {field, key_boundaries}, field_boundaries ->
      if is_map(key_boundaries) do
        normalized =
          key_boundaries
          |> stringify_keys()
          |> Enum.reduce(%{}, fn {key, trust_boundaries}, normalized ->
            trust_boundaries =
              trust_boundaries
              |> List.wrap()
              |> Enum.map(&encode_json_value/1)
              |> Enum.reject(&(&1 in [nil, ""]))
              |> Enum.uniq()
              |> Enum.sort()

            if trust_boundaries == [] do
              normalized
            else
              Map.put(normalized, key, trust_boundaries)
            end
          end)

        Map.update(field_boundaries, field, normalized, fn existing ->
          Map.merge(existing, normalized, fn _key, left, right ->
            (left ++ right) |> Enum.uniq() |> Enum.sort()
          end)
        end)
      else
        field_boundaries
      end
    end)
  end

  defp merge_feedback_field_trust_boundaries(field_boundaries, _incoming),
    do: field_boundaries
end
