defmodule Orbital.Components.OperatingConditions do
  @moduledoc "Sourced inputs for one study of a fixed spacecraft assembly."
  use Orbital.Artifact.Spec,
    contract: "operating_conditions.v1",
    family: "operating_conditions",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.{Design, Fields}
  @categories ~w(environment initial_state loads policy envelope)
  schema_contract_field()
  field :id, Fields.record_id(), required: true
  field :revision, Fields.text(), required: true

  for category <- @categories do
    field String.to_atom(category),
          map_of(nested(Design.Parameter), key_pattern: Fields.stem_pattern()),
          required: category != "envelope"
  end

  def semantic_checks(document, path) do
    {_, duplicates} =
      for category <- @categories,
          {name, _} <- Map.get(document, category, %{}),
          reduce: {MapSet.new(), []} do
        {seen, errors} ->
          if MapSet.member?(seen, name) do
            {seen,
             [
               problem(
                 "#{path}.#{category}.#{name}",
                 "duplicate_condition",
                 "name appears in multiple categories"
               )
               | errors
             ]}
          else
            {MapSet.put(seen, name), errors}
          end
      end

    duplicates
  end

  @doc "Build the trace from applied study inputs to their source document."
  def evidence(document, compilation_digest, origins, findings) do
    %{
      "compilation_sha256" => compilation_digest,
      "conditions" =>
        Map.take(document, ~w(id revision))
        |> Map.put("sha256", Orbital.Artifact.Encoding.content_digest(document)),
      "provenance" => origins,
      "temperature_findings" => findings
    }
  end

  def origin(input),
    do: %{
      "condition" => %{
        "category" => input.category,
        "name" => input.name,
        "subtree_path" => input.path
      }
    }

  @doc "Trace leaves of a structured input to their positions in the sourced value."
  def trace(input, key, origins), do: trace(input.value, key, input, origins)

  defp trace(value, key, input, origins) do
    origins = Map.put(origins, key, origin(input))

    cond do
      is_list(value) ->
        value
        |> Enum.with_index()
        |> Enum.reduce(origins, fn {item, i}, acc ->
          trace(item, "#{key}[#{i}]", %{input | path: "#{input.path}[#{i}]"}, acc)
        end)

      is_map(value) ->
        Enum.reduce(value, origins, fn {field, item}, acc ->
          suffix =
            if Regex.match?(~r/^[A-Za-z_][A-Za-z0-9_]*\z/, field),
              do: "." <> field,
              else: "[" <> IO.iodata_to_binary(:json.encode(field)) <> "]"

          trace(item, key <> suffix, %{input | path: input.path <> suffix}, acc)
        end)

      true ->
        origins
    end
  end

  def temperature_findings(nil, _), do: {:ok, [%{"kind" => "no_study_envelope"}]}

  def temperature_findings(%{value: %{"min" => lo, "max" => hi} = range}, fidelity)
      when is_number(lo) and is_number(hi) and lo >= 0 and hi >= lo and map_size(range) == 2 do
    findings =
      for entry <- fidelity["entries"],
          binding <- entry["bindings"],
          {id, fact} <- binding["facts"],
          fact["usage"] in ["selected", "ancestor"],
          kelvin = kelvin(get_in(fact, ["conditions", "temperature"])),
          kelvin == :unknown or kelvin < lo or kelvin > hi do
        %{
          "instance" => entry["instance"],
          "component" => entry["component"],
          "fact" => id,
          "kind" =>
            if(kelvin == :unknown,
              do: "measurement_temperature_unavailable",
              else: "measurement_outside_study_range"
            )
        }
        |> then(fn row ->
          if kelvin == :unknown, do: row, else: Map.put(row, "measurement_k", kelvin)
        end)
      end

    {:ok, Enum.uniq(findings) |> Enum.sort()}
  end

  def temperature_findings(_, _),
    do:
      {:error,
       [
         issue(
           "$.envelope.equipment_temperature_k.value",
           "expected ordered nonnegative min and max in kelvin"
         )
       ]}

  defp kelvin(%{"unit" => "K", "value" => v}), do: v
  defp kelvin(%{"unit" => "Cel", "value" => v}), do: v + 273.15
  defp kelvin(_), do: :unknown

  def problem(path, kind, message), do: Map.put(issue(path, message), "kind", kind)

  @doc "Validate a conditions document against a consumer's category and unit declarations."
  def inputs(document, accepted, hardware_names) do
    with [] <- issues(document) do
      values =
        for category <- @categories, {name, parameter} <- Map.get(document, category, %{}) do
          path = "$.#{category}.#{name}"

          cond do
            name in hardware_names ->
              {:error,
               problem(path, "condition_shadows_hardware", "value is supplied by hardware")}

            not Map.has_key?(Map.get(accepted, category, %{}), name) ->
              {:error, problem(path, "unknown_condition", "unexpected input for this category")}

            parameter["unit"] != accepted[category][name] ->
              {:error, issue(path <> ".unit", "expected #{inspect(accepted[category][name])}")}

            true ->
              {:ok, name,
               %{
                 name: name,
                 value: parameter["value"],
                 category: category,
                 path: path <> ".value"
               }}
          end
        end

      case for {:error, error} <- values, do: error do
        [] -> {:ok, Map.new(for {:ok, name, value} <- values, do: {name, value})}
        errors -> {:error, errors}
      end
    else
      errors -> {:error, errors}
    end
  end
end
