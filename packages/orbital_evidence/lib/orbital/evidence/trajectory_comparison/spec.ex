defmodule Orbital.Evidence.TrajectoryComparison.Spec do
  @moduledoc "Versioned evidence from an independent reference-trajectory comparison."
  use Orbital.Artifact.Spec,
    contract: "reference_trajectory_comparison.v1",
    family: "reference_trajectory_comparison",
    version: 1,
    nested_contracts: []

  alias Orbital.Artifact.PrimitiveValidation
  alias Orbital.Evidence.TrajectoryComparison, as: Comparison

  schema_version_field()
  schema_contract_field(required: true)

  field :bundle, :object, required: true do
    field(:manifest_sha256, :string, required: true, pattern: "^[0-9a-f]{64}$")
    field(:source_sha256, :string, required: true, pattern: "^[0-9a-f]{64}$")
    field(:reference_sha256, :string, required: true, pattern: "^[0-9a-f]{64}$")
  end

  field :reference_tool, :object, required: true do
    field(:name, :string, required: true)
    field(:version, :string, required: true)
    field(:source_files, map_of(string(pattern: "^[0-9a-f]{64}$")), required: true)
  end

  field :cases, list_of(:object), required: true do
    field(:id, :string, required: true)
    field(:run, :map, required: true)

    field :coordinates, :object, required: true do
      field(:frame, :string, required: true, min: 1)
      field(:time_scale, :string, required: true, min: 1)
      field(:epoch_origin, :string, required: true, min: 1)
      field(:position_unit, :string, required: true, const: "m")
      field(:velocity_unit, :string, required: true, const: "m/s")
    end

    field :policy, :object, required: true do
      field(:kind, :string, required: true, const: "constant")
      field(:rationale, :string, required: true, min: 1)

      field :limits, map_of(:object), required: true do
        field(:unit, :string, required: true)
        field(:bound, :number, required: true, min: 0)
      end
    end

    field :quantities, map_of(:object), required: true do
      field(:unit, :string, required: true)
      field(:count, :integer, required: true, min: 1)
      field(:max, :number, required: true, min: 0)
      field(:worst_epoch_s, :number, required: true)
      field(:rms, :number, required: true, min: 0)
      field(:margin, :number, required: true, nullable: true, min: 0)
      field(:status, :string, required: true)
    end

    field(:status, :string, required: true)
  end

  field(:status, :string, required: true)

  def semantic_checks(artifact, path) do
    cases = artifact["cases"]

    if is_list(cases) and cases != [] and Enum.all?(cases, &valid_case?/1) and
         artifact["status"] == Comparison.overall(cases) do
      []
    else
      [
        PrimitiveValidation.error(
          path,
          "expected complete summaries consistent with the declared policy and overall status"
        )
      ]
    end
  end

  defp valid_case?(%{"policy" => p, "quantities" => q, "status" => s}) when is_map(q) do
    Comparison.validate_policy(p) == :ok and Comparison.valid_quantities?(q, p) and
      Enum.all?(q, fn {key, summary} ->
        valid_summary?(key, summary, get_in(p, ["limits", key, "bound"]))
      end) and
      length(Enum.uniq(Enum.map(Map.values(q), & &1["count"]))) == 1 and
      s == Comparison.overall(Map.values(q))
  end

  defp valid_case?(_), do: false

  defp valid_summary?(
         key,
         %{
           "count" => n,
           "max" => m,
           "rms" => r,
           "worst_epoch_s" => t,
           "unit" => u,
           "status" => s,
           "margin" => margin
         },
         bound
       ) do
    is_integer(n) and n > 0 and is_number(m) and m >= 0 and is_number(r) and r >= 0 and
      r <= m * (1 + 1.0e-14) and is_number(t) and u == Comparison.unit(key) and
      s == Comparison.status(m, bound) and margin == (bound && m / bound)
  end

  defp valid_summary?(_, _, _), do: false
end
