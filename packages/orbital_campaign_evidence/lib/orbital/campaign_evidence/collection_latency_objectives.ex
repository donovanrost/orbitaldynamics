defmodule Orbital.CampaignEvidence.CollectionLatencyObjectives do
  @moduledoc false

  alias Orbital.CampaignEvidence.ScalarValues

  alias Orbital.CampaignEvidence.Common.CollectionLatencyObjectiveType

  @latency_limit_fields [
    "max_latency_s",
    "required_latency_s",
    "target_latency_s",
    "latency_limit_s",
    "max_delivery_latency_s",
    "required_delivery_latency_s",
    "target_delivery_latency_s"
  ]

  def objective?(%{"type" => type} = objective) do
    CollectionLatencyObjectiveType.supported?(type) and is_number(limit_s(objective))
  end

  def objective?(_objective), do: false

  def limit_s(objective) do
    Enum.find_value(@latency_limit_fields, fn field ->
      case ScalarValues.numeric_or_nil(Map.get(objective, field)) do
        value when is_number(value) -> value
        _value -> nil
      end
    end)
  end
end
