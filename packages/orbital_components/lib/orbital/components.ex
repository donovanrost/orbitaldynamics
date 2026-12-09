defmodule Orbital.Components do
  @moduledoc "Resolve model parameters from the exact revision of a cited component."
  alias Orbital.Artifact.Spec
  alias Orbital.Components.{Binding, Record}

  @doc "Validate the binding and record, verify the pin and return its selected numeric parameters."
  def resolve(binding, record) do
    with [] <- Binding.issues(binding),
         [] <- Record.issues(record),
         [] <- pin_issues(binding["component"], record) do
      Enum.reduce_while(binding["parameters"], {:ok, %{}}, fn {name, selection}, {:ok, values} ->
        fact = record["facts"][selection["fact"]]

        cond do
          fact == nil ->
            {:halt, error(name, "unknown fact")}

          fact["type"] != "quantity" ->
            {:halt, error(name, "expected a quantity fact")}

          fact["unit"] != selection["unit"] ->
            {:halt, error(name, "unit must match exactly")}

          not Map.has_key?(fact, selection["statistic"]) ->
            {:halt, error(name, "statistic absent from fact")}

          true ->
            {:cont, {:ok, Map.put(values, name, fact[selection["statistic"]])}}
        end
      end)
    else
      issues -> {:error, issues}
    end
  end

  defp pin_issues(pin, record) do
    expected = %{
      "id" => record["id"],
      "record_revision" => record["record_revision"],
      "sha256" => Record.digest(record)
    }

    for {key, value} <- expected,
        pin[key] != value,
        do: Spec.issue("$.component.#{key}", "component pin does not match record")
  end

  defp error(name, message), do: {:error, [Spec.issue("$.parameters.#{name}", message)]}
end
