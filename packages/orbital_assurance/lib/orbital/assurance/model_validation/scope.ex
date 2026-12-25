defmodule Orbital.Assurance.ModelValidation.Scope do
  @moduledoc """
  Exact sample coverage. Providers supply canonical, string-keyed parameters in
  the record's units. Numeric equality permits equivalent integer and float
  representations. Extra parameters, missing inputs and prefixes do not match.
  """

  @spec coverage(map(), map()) :: {:covered, String.t()} | {:outside, [atom()]}
  def coverage(%{"scope" => %{"regions" => regions}}, parameters)
      when is_list(regions) and is_map(parameters) and map_size(parameters) > 0 do
    case Enum.find(regions, fn
           %{"id" => id, "parameters" => sample} when is_binary(id) -> sample == parameters
           _ -> false
         end) do
      nil -> {:outside, [:unmeasured_configuration]}
      region -> {:covered, region["id"]}
    end
  end

  def coverage(_, _), do: {:outside, [:missing_scope_or_parameters]}
end
