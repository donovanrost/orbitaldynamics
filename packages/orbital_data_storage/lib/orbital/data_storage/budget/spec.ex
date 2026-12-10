defmodule Orbital.DataStorage.Budget.Spec do
  @moduledoc false
  use Orbital.Artifact.Spec,
    contract: "data_budget.v1",
    family: "data_budget",
    version: 1,
    closed: true,
    nested_contracts: []

  schema_contract_field()
  field(:id, :stable_id, required: true)
  field(:playback, :string, required: true, const: "fifo")
  field(:overflow, :string, required: true, const: "reject_incoming")
  field(:delivery, :string, required: true, const: "end_of_transmission")
  field(:assets, map_of(nested(Orbital.DataStorage.Budget.AssetSpec)), required: true)
  field(:spacecraft, :object, required: true)
  field(:fleet, :object, required: true)

  field :policy, :object, required: true, closed: true do
    field(:max_lost_bit, :number, min: 0)
    field(:max_backlog_bit, :number, min: 0)
    field(:max_product_latency_s, :number, min: 0)
    field(:require_link_derived_capacity, :boolean)
  end

  field(:closure, :object, required: true)

  def semantic_checks(a, path) do
    case Orbital.DataStorage.replay(a) do
      :ok -> []
      {:error, msg} -> [issue(path, msg)]
    end
  end
end
