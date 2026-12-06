defmodule Orbital.Review.OperatorReview.RiskReview do
  @moduledoc false

  alias Orbital.Lineage.Rows
  alias Orbital.Review.Families.RiskReview.ReviewRows, as: FamilyReviewRows

  import Orbital.Review.Families.Support.RowSupport, only: [stringify_keys: 1]

  def rows(risks, source) do
    risks
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {risk, index} ->
      risk_type = Map.get(risk, "type", "risk")

      Rows.build(FamilyReviewRows.spec(), risk, %{
        source: source,
        index: index,
        bound: %{risk_type: risk_type}
      })
    end)
  end
end
