defmodule Orbital.Estimation.Evidence.FilterHistory do
  @moduledoc "Versioned od filter history evidence contract."
  use Orbital.Artifact.Spec,
    contract: "od_filter_history.v1",
    family: "od_filter_history",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:filter, enum(~w(extended unscented)))
  field(:count, :integer, required: true)
  field(:axes, :integer, required: true)
  field(:epoch_scale, :string, required: true)
  field(:epoch_seconds, :map, required: true)
  field(:epoch_femtoseconds, :map, required: true)
  field(:kinds, list_of(:string), required: true)
  field(:filtered, :map, required: true)
  field(:factor, :map, required: true)
  field(:smoothed, :map, required: true)
  field(:smoothed_factor, :map, required: true)
end
