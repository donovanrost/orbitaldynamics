defmodule Orbital.Components do
  @moduledoc "Resolve model parameters from the exact revision of a cited component."
  alias Orbital.Artifact.Spec
  alias Orbital.Components.{Binding, Record}

  @doc "Validate the binding and record, verify the pin and return its selected numeric parameters."
  def resolve(binding, record) do
    with [] <- Binding.issues(binding),
         [] <- Record.issues(record) do
      resolve_validated(binding, record, Record.digest(record))
    else
      issues -> {:error, issues}
    end
  end

  @doc false
  def resolve_validated(binding, record, digest) do
    with [] <- pin_issues(binding["component"], record, digest) do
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

  defp pin_issues(pin, record, digest) do
    expected = %{
      "id" => record["id"],
      "record_revision" => record["record_revision"],
      "sha256" => digest
    }

    for {key, value} <- expected,
        pin[key] != value,
        do: Spec.issue("$.component.#{key}", "component pin does not match record")
  end

  defp error(name, message), do: {:error, [Spec.issue("$.parameters.#{name}", message)]}
end
