defmodule OrbitalWorkbench.Catalog.Bindings do
  @moduledoc "Suggest exact fact selections and validate authored choices against planner declarations."
  alias Orbital.Components.{Record, FidelityDeclaration}
  alias Orbital.MissionReference.Design
  alias Orbital.Artifact.Spec

  def declarations(kind) do
    Enum.filter(Design.fidelity_declarations(), fn d ->
      d["component_kinds"] == "any" or kind in d["component_kinds"]
    end)
  end

  def options(record) do
    for d <- declarations(record["kind"]) do
      slots =
        if unit = d["named_parameter_unit"] do
          # Fleet policy occupies the selected steady state throughout each mode.
          %{
            "steady_power_w" => %{
              "property" => "equipment_input_power",
              "unit" => unit,
              "required" => true,
              "description" => "Steady equipment input power"
            }
          }
        else
          d["binding_parameters"]
        end

      candidates =
        Map.new(slots, fn {name, s} ->
          choices =
            for {id, f} <- record["facts"],
                f["type"] == "quantity",
                f["unit"] == s["unit"],
                f["property"] == s["property"],
                stat <- ~w(value min typ max),
                is_number(f[stat]),
                do: %{"fact" => id, "unit" => f["unit"], "statistic" => stat}

          {name, choices}
        end)

      missing = for {k, s} <- slots, s["required"] and candidates[k] == [], do: k

      status =
        cond do
          map_size(slots) == 0 or missing != [] ->
            "unavailable"

          Enum.any?(candidates, fn {_, v} ->
            length(v) > 1 or match?([%{"statistic" => s}] when s != "value", v)
          end) ->
            "ambiguous"

          true ->
            "available"
        end

      Map.merge(d, %{
        "candidates" => candidates,
        "status" => status,
        "missing" => missing,
        "binding_parameters" => slots
      })
    end
  end

  def defaults(record) do
    options(record)
    |> Enum.filter(&(&1["status"] == "available"))
    |> Enum.uniq_by(& &1["model"]["id"])
    |> Map.new(fn d ->
      {d["model"]["variant"], for({k, [v]} <- d["candidates"], into: %{}, do: {k, v})}
    end)
  end

  def build(record, choices) do
    with [] <- Record.issues(record) do
      choices = if is_nil(choices), do: defaults(record), else: choices

      if is_map(choices),
        do: select(record, choices),
        else: {:error, [Spec.issue("$.selections", "expected variant selections")]}
    else
      errors -> {:error, errors}
    end
  end

  defp select(record, choices) do
    pin = record |> Map.take(~w(id record_revision)) |> Map.put("sha256", Record.digest(record))
    ds = Map.new(declarations(record["kind"]), &{&1["model"]["variant"], &1})

    Enum.reduce_while(choices, {:ok, []}, fn {variant, params}, {:ok, acc} ->
      path = "$.selections.#{variant}"
      d = ds[variant]
      model = d && d["model"]

      b = %{
        "schema_contract" => "component_binding.v1",
        "id" => record["id"] <> "." <> variant,
        "binding_revision" => record["record_revision"],
        "component" => pin,
        "model" => model,
        "parameters" => params
      }

      with true <- d != nil and not Enum.any?(acc, &(&1["model"]["id"] == model["id"])),
           {:ok, _} <- Orbital.Components.resolve(b, record),
           [] <- FidelityDeclaration.selection_issues(d, b, record["kind"], path),
           [] <- supported_states(d, params, path) do
        {:cont, {:ok, [b | acc]}}
      else
        false ->
          {:halt,
           {:error, [Spec.issue(path, "unknown variant or multiple variants for one model")]}}

        {:error, issues} ->
          {:halt,
           {:error,
            Enum.map(
              issues,
              &Map.update!(&1, "path", fn p ->
                path <> String.replace_prefix(p, "$.parameters", "")
              end)
            )}}

        issues ->
          {:halt, {:error, issues}}
      end
    end)
  end

  defp supported_states(%{"named_parameter_unit" => _}, params, path) when map_size(params) != 1,
    do: [Spec.issue(path, "Select one steady equipment state for all operating modes.")]

  defp supported_states(_, _, _), do: []
end
