defmodule OrbitalDynamics.Schema.PolicyContextJsonSchema do
  @moduledoc false

  def properties(fields) do
    fields.string
    |> OrbitalDynamics.Contracts.CommonJsonSchema.string_properties()
    |> Map.merge(
      OrbitalDynamics.Contracts.CommonJsonSchema.string_array_properties(fields.string_array)
    )
    |> Map.merge(
      OrbitalDynamics.Contracts.CommonJsonSchema.string_or_array_properties(
        fields.string_or_array
      )
    )
    |> Map.merge(OrbitalDynamics.Contracts.CommonJsonSchema.number_properties(fields.number))
    |> Map.merge(OrbitalDynamics.Contracts.CommonJsonSchema.integer_properties(fields.integer))
    |> Map.merge(
      OrbitalDynamics.Contracts.CommonJsonSchema.non_negative_integer_properties(
        fields.non_negative_integer
      )
    )
    |> Map.merge(OrbitalDynamics.Contracts.CommonJsonSchema.boolean_properties(fields.boolean))
  end
end
