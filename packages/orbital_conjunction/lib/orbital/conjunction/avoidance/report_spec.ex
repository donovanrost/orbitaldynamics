defmodule Orbital.Conjunction.Avoidance.ReportSpec do
  @moduledoc "Contract for a numerically verified, single-encounter maneuver trade."
  use Orbital.Artifact.Spec,
    contract: "avoidance_trade_report.v1",
    family: "avoidance_trade_report",
    version: 1,
    nested_contracts: []

  alias Orbital.Artifact.Encoding
  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  schema_contract_field()
  field(:report_sha256, :string, required: true)
  field(:inputs, :map, required: true)
  field(:baseline, :map, required: true)
  field(:catalog, :map, required: true)

  field :frontiers, list_of(:object), required: true do
    field(:burn_s, :number, required: true)
    field(:direction, list_of(:number), required: true)

    field(
      :status,
      enum(~w(already_clear feasible lower_bound_feasible excluded unresolved infeasible review)),
      required: true
    )

    field(:reason, :string)
    field(:evaluations, :integer, required: true, min: 0)
    field(:linear_dv_m_s, :number, nullable: true)
    field(:linear_at_pass, :map)
    field(:fail, :map, nullable: true)
    field(:pass, :map)
    field(:propellant_kg, :number)
    field(:finite, :map, nullable: true)
    field(:screen, :map)
    field(:evidence, :map)
    field(:impacts, list_of(:map))

    field :surface, list_of(:object), required: true do
      field(:dv_m_s, :number, required: true)
      field(:miss_km, :number, required: true)
      field(:pc, :number, required: true)
    end
  end

  field :epochs, list_of(:object), required: true do
    field(:burn_s, :number, required: true)
    field(:minimum, :map, required: true, nullable: true)
    field(:clear_minimum, :map, required: true, nullable: true)
  end

  def semantic_checks(r, path) do
    if Encoding.content_digest(Map.delete(r, "report_sha256")) == r["report_sha256"] and
         Enum.all?(r["frontiers"], &review_gate?(&1, r["inputs"])) and
         Enum.all?(r["frontiers"], &valid?(&1, r["inputs"]["threshold"])) and
         summaries(r["frontiers"]) == Encoding.encode_value(r["epochs"]) do
      []
    else
      [error(path, "invalid trade digest, verification bracket or epoch selection")]
    end
  end

  defp review_gate?(%{"status" => status} = row, %{
         "pc3d" => options,
         "threshold" => ["pc", limit],
         "crossing" => "nominal_2d"
       })
       when status in ~w(already_clear feasible lower_bound_feasible) do
    evidence = row["evidence"]

    evidence["review_reasons"] == [] and
      case evidence["pc3d"] do
        %{
          "status" => "converged",
          "review?" => false,
          "nc" => x,
          "reason" => "below_numerical_range",
          "peaks" => 0,
          "edge?" => false,
          "pop_failures" => 0
        }
        when x == 0 ->
          true

        %{"status" => "converged", "review?" => false, "nc" => nc} when is_number(nc) ->
          nc > 0 and nc <= limit

        %{"status" => "skipped", "reason" => "not_triggered", "trigger" => []} ->
          options["mode"] == "triggered"

        _ ->
          false
      end
  end

  defp review_gate?(_, %{"pc3d" => _} = inputs), do: inputs["crossing"] == "nominal_2d"
  defp review_gate?(_, _), do: true

  defp valid?(
         %{
           "status" => "feasible",
           "pass" => %{"dv_m_s" => p} = pass,
           "fail" => %{"dv_m_s" => f} = fail
         },
         threshold
       )
       when is_number(p) and is_number(f) do
    p > f and f > 0 and p - f <= max(1.0e-8, p * 0.001) and meets?(pass, threshold) and
      not meets?(fail, threshold)
  end

  defp valid?(%{"status" => "feasible"}, _), do: false

  defp valid?(%{"status" => s, "pass" => %{"dv_m_s" => d} = p}, threshold)
       when s in ["already_clear", "lower_bound_feasible"] and is_number(d),
       do: meets?(p, threshold)

  defp valid?(r, _), do: r["status"] not in ["already_clear", "lower_bound_feasible"]
  defp meets?(%{"pc" => p}, ["pc", x]) when is_number(p) and is_number(x), do: p <= x
  defp meets?(%{"miss_km" => m}, ["miss_km", x]) when is_number(m) and is_number(x), do: m >= x
  defp meets?(_, _), do: false

  def summaries(rows) do
    for group <- Enum.chunk_by(rows, & &1["burn_s"]) do
      accepted =
        Enum.filter(
          group,
          &(&1["status"] in ["already_clear", "lower_bound_feasible", "feasible"])
        )

      clear = Enum.filter(accepted, &match?(%{"screen" => %{"status" => "clear"}}, &1))

      %{
        "burn_s" => hd(group)["burn_s"],
        "minimum" => best(accepted),
        "clear_minimum" => best(clear)
      }
    end
  end

  defp best([]), do: nil

  defp best(rows) do
    row = Enum.min_by(rows, & &1["pass"]["dv_m_s"])
    %{"direction" => row["direction"], "dv_m_s" => row["pass"]["dv_m_s"]}
  end
end
