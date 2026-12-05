defmodule OrbitalDynamics.Activity.Lifecycle.TransitionPolicy do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.Activity.Lifecycle
  alias OrbitalDynamics.Activity.Lifecycle.TransitionReviewPolicy

  def build(_field, value, value), do: nil

  def build(field, nil, to),
    do:
      %{"field" => field, "transition_type" => "added", "to" => to}
      |> Map.merge(transition_semantics(field, nil, to))

  def build(field, from, nil),
    do:
      %{"field" => field, "transition_type" => "removed", "from" => from}
      |> Map.merge(transition_semantics(field, from, nil))

  def build(field, from, to),
    do:
      %{"field" => field, "transition_type" => "changed", "from" => from, "to" => to}
      |> Map.merge(transition_semantics(field, from, to))

  defp transition_semantics("status", from, to) do
    %{
      "from_category" => Lifecycle.row_status_category(from),
      "to_category" => Lifecycle.row_status_category(to)
    }
    |> Map.merge(TransitionReviewPolicy.status_review(from, to))
    |> Encoding.compact_map()
  end

  defp transition_semantics("approval_status", from, to) do
    %{
      "from_category" => Lifecycle.row_approval_category(from),
      "to_category" => Lifecycle.row_approval_category(to)
    }
    |> Map.merge(TransitionReviewPolicy.approval_review(from, to))
    |> Encoding.compact_map()
  end

  defp transition_semantics(_field, _from, _to), do: %{}
end
