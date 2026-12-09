defmodule Orbital.Evidence.TrajectoryComparison.SpecV2 do
  @moduledoc "Versioned evidence from an independent reference-trajectory comparison."
  use Orbital.Artifact.Spec,
    contract: "reference_trajectory_comparison.v2",
    family: "reference_trajectory_comparison",
    version: 2,
    nested_contracts: []

  alias Orbital.Evidence.TrajectoryComparison.ElapsedPolicy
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
      field(:kind, enum(~w(constant linear_in_elapsed_time)), required: true)
      field(:origin_s, :number)
      field(:rationale, :string, required: true, min: 1)

      field :limits, map_of(:object), required: true do
        field(:unit, :string, required: true)
        field(:bound, :number, min: 0)
        field(:floor, :number, min: 0)
        field(:rate, :number, min: 0)
        field(:rate_unit, :string)
      end
    end

    field :quantities, map_of(:object), required: true do
      field(:unit, :string, required: true)
      field(:count, :integer, required: true, min: 1)
      field(:max, :number, required: true, min: 0)
      field(:worst_epoch_s, :number, required: true)
      field(:rms, :number, required: true, min: 0)
      field(:limiting_epoch_s, :number, required: true, nullable: true)
      field(:limiting_residual, :number, required: true, nullable: true, min: 0)
      field(:limiting_bound, :number, required: true, nullable: true, min: 0)
      field(:max_ratio, :number, required: true, nullable: true, min: 0)
      field(:status, :string, required: true)
    end

    field(:status, :string, required: true)
  end

  field(:status, :string, required: true)

  def semantic_checks(artifact, path) do
    cases = Orbital.Artifact.Encoding.stringify_keys(artifact["cases"])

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
    valid_policy?(p) and Comparison.valid_quantities?(q, p) and
      Enum.all?(q, fn {key, summary} ->
        valid_summary?(key, summary, p)
      end) and
      length(Enum.uniq(Enum.map(Map.values(q), & &1["count"]))) == 1 and
      s == Comparison.overall(Map.values(q))
  end

  defp valid_case?(_), do: false

  defp valid_policy?(%{"kind" => "linear_in_elapsed_time"} = p),
    do: ElapsedPolicy.validate(p) == :ok

  defp valid_policy?(p), do: Comparison.validate_policy(p) == :ok

  defp valid_summary?(
         key,
         %{"count" => n, "max" => peak, "worst_epoch_s" => t, "rms" => rms, "unit" => u} = q,
         p
       ) do
    is_integer(n) and n > 0 and is_number(peak) and peak >= 0 and is_number(rms) and rms >= 0 and
      rms <= peak * (1 + 1.0e-14) and is_number(t) and u == Comparison.unit(key) and
      limiting?(q, p, p["limits"][key])
  end

  defp valid_summary?(_, _, _), do: false

  defp limiting?(q, _, nil),
    do:
      q["status"] == "diagnostic" and
        Enum.all?(~w(limiting_epoch_s limiting_residual limiting_bound max_ratio), &is_nil(q[&1]))

  defp limiting?(
         %{"limiting_epoch_s" => t, "limiting_residual" => n, "limiting_bound" => b} = q,
         p,
         limit
       )
       when is_number(t) and is_number(n) and is_number(b) do
    consistent =
      case p do
        %{"kind" => "constant"} ->
          n == q["max"] and t == q["worst_epoch_s"] and b == limit["bound"]

        %{"origin_s" => origin} ->
          peak_time = q["worst_epoch_s"]
          peak_bound = ElapsedPolicy.bound(limit, peak_time, origin)

          t >= origin and peak_time >= origin and b == ElapsedPolicy.bound(limit, t, origin) and
            (t != peak_time or n == q["max"]) and
            ElapsedPolicy.ratio(n, b) >= ElapsedPolicy.ratio(q["max"], peak_bound)
      end

    consistent and n >= 0 and n <= q["max"] and q["max_ratio"] == ElapsedPolicy.ratio(n, b) and
      q["status"] == Comparison.status(n, b)
  end

  defp limiting?(_, _, _), do: false
end
