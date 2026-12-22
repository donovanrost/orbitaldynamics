defmodule Orbital.Estimation.Evidence.Residuals do
  @moduledoc "Versioned od residuals evidence contract."
  use Orbital.Artifact.Spec,
    contract: "od_residuals.v1",
    family: "od_residuals",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:filter, enum(~w(extended unscented)))
  field(:method, enum(~w(batch filter)), required: true)
  field(:count, :integer, required: true)

  field :dictionaries, :object, required: true do
    field(:id, :list, required: true)
    field(:type, :list, required: true)
    field(:frame, :list, required: true)
    field(:units, :list, required: true)
    field(:station_id, :list, required: true)
    field(:track_id, :list, required: true)
    field(:status, :list, required: true)
    field(:reason, :list, required: true)
    field(:epoch_scale, :list, required: true)
  end

  field :columns, :object, required: true do
    field(:id, :list, required: true)
    field(:type, :list, required: true)
    field(:frame, :list, required: true)
    field(:units, :list, required: true)
    field(:station_id, :list, required: true)
    field(:track_id, :list, required: true)
    field(:status, :list, required: true)
    field(:reason, :list, required: true)
    field(:epoch_scale, :list, required: true)
    field(:dimension, :list, required: true)
    field(:component_offsets, :list, required: true)
    field(:index, :list, required: true)
    field(:epoch_seconds, :map, required: true)
    field(:epoch_femtoseconds, :map, required: true)
  end

  field :vectors, :object, required: true do
    field(:raw, :map, required: true)
    field(:whitened, :map, required: true)
  end
end
