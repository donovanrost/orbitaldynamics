defmodule Orbital.Campaign.Planner.StrategyMetrics do
  @moduledoc false
  alias Orbital.CampaignEvidence.{DownlinkObjectiveRequirements, ScalarValues}
  alias Orbital.Artifact.Encoding

  # Resource evidence is needed before policy evaluation and uses its own
  # filtered activity set. It shares the exceptional scoring arithmetic.
  def downlink_completion_ratio(activities, request) do
    activities |> objectives(request) |> completion() |> elem(4)
  end

  def objectives(activities, request) do
    objectives =
      case DownlinkObjectiveRequirements.objectives(request.mission_state) do
        [] -> [nil]
        rows -> rows
      end

    Enum.map(objectives, fn objective ->
      required =
        DownlinkObjectiveRequirements.required_contacts(
          objective || request.mission_state,
          request.prior_plan
        )

      mb = DownlinkObjectiveRequirements.required_mb(objective || %{})
      planned = DownlinkObjectiveRequirements.planned_count(activities, objective)
      planned_mb = DownlinkObjectiveRequirements.planned_mb(activities, objective)

      declared =
        is_nil(objective) or
          is_number(ScalarValues.numeric_or_nil(objective["required_contacts"]))

      row = {required, planned, mb, planned_mb, declared}
      # Preserve division errors before processing the next objective.
      unless ordinary?(row), do: ratio(row)
      row
    end)
  end

  def ordinary?({required, _, mb, planned_mb, _}) do
    bounded?(required) and bounded?(planned_mb) and
      (is_nil(mb) or (bounded?(mb) and (mb <= 0 or mb >= 1.0e-50)))
  end

  def bounded?(n) when is_integer(n),
    do: n >= -9_223_372_036_854_775_808 and n <= 9_223_372_036_854_775_807

  def bounded?(n), do: is_float(n) and abs(n) <= 1.0e50

  def completion(rows) do
    volumes = for {_, _, v, _, _} <- rows, is_number(v), do: v

    {Enum.sum_by(rows, &elem(&1, 0)), Enum.sum_by(rows, &elem(&1, 1)),
     if(volumes != [], do: Enum.sum(volumes)), Enum.sum_by(rows, &elem(&1, 3)),
     Enum.sum_by(rows, &ratio/1) / length(rows)}
  end

  defp ratio({required, planned, mb, planned_mb, declared}) do
    volume? = is_number(mb) and mb > 0.0
    contact = if declared or not volume?, do: min(planned / max(required, 1), 1.0)
    volume = if volume?, do: min(planned_mb / mb, 1.0)
    [contact, volume] |> Enum.reject(&is_nil/1) |> Enum.min()
  end

  def report({required, planned, mb, planned_mb, ratio}) do
    Encoding.compact_map(%{
      "required_contacts" => required,
      "planned_contacts" => planned,
      "required_downlink_mb" => mb,
      "planned_downlink_mb" => planned_mb,
      "ratio" => ratio
    })
  end
end
