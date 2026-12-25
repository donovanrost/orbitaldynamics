defmodule Orbital.Assurance.ModelValidation.InputBinding do
  @moduledoc "Project source-local warnings and failures onto explicitly declared case inputs."
  @ref ~r/\A[a-z0-9][a-z0-9._-]*@sha256:[0-9a-f]{64}\z/
  @role ~r/\A[a-z0-9][a-z0-9._-]*\z/

  def bind(ids, inputs, findings) when is_map(inputs) and is_list(findings) do
    with true <- Enum.sort(ids) == Enum.sort(Map.keys(inputs)),
         true <- Enum.all?(Map.values(inputs), &valid_inputs?/1),
         refs = MapSet.new(for {_, rows} <- inputs, row <- rows, do: row["ref"]),
         true <- Enum.all?(findings, &valid_finding?(&1, refs)) do
      {:ok,
       Map.new(inputs, fn {id, rows} ->
         used = Enum.map(rows, & &1["ref"])
         issues = Enum.filter(findings, &(&1["outcome"] in ~w(warn fail) and &1["ref"] in used))
         {id, %{"inputs" => rows, "findings" => issues}}
       end)}
    else
      _ -> {:error, :invalid_input_binding}
    end
  end

  def bind(_, _, _), do: {:error, :invalid_input_binding}

  defp valid_inputs?(rows) when is_list(rows) do
    Enum.all?(rows, fn
      %{"role" => role, "ref" => ref} = row
      when map_size(row) == 2 and is_binary(role) and is_binary(ref) ->
        Regex.match?(@role, role) and Regex.match?(@ref, ref)

      _ ->
        false
    end) and Enum.uniq_by(rows, & &1["role"]) == rows
  end

  defp valid_inputs?(_), do: false

  defp valid_finding?(
         %{
           "ref" => ref,
           "kind" => kind,
           "check" => check,
           "measurement" => _,
           "outcome" => action
         },
         refs
       )
       when is_binary(kind) and is_binary(check) and action in ~w(pass allow warn fail),
       do: MapSet.member?(refs, ref)

  defp valid_finding?(_, _), do: false
end
