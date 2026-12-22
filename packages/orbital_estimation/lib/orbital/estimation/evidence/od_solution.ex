defmodule Orbital.Estimation.Evidence.Solution do
  @moduledoc "Versioned od solution evidence contract."
  use Orbital.Artifact.Spec,
    contract: "od_solution.v1",
    family: "od_solution",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:filter, enum(~w(extended unscented)))
  field(:method, enum(~w(batch filter filter_smoothed)), required: true)

  field :epoch, :object, required: true do
    field(:scale, :string, required: true)
    field(:seconds, :integer, required: true)
    field(:femtoseconds, :integer, required: true)
  end

  field :frame, :object, required: true do
    field(:name, :string, required: true)
    field(:orientation, :string, required: true)
    field(:center, :string, required: true)
  end

  field(:central_body, :string, required: true)
  field(:state, list_of(:number), required: true)
  field(:parameters, list_of(:map), required: true)

  field :joint_covariance, :object, required: true do
    field(:axes, :list, required: true)
    field(:units, list_of(:string), required: true)
    field(:representation, enum(~w(covariance lower_factor)), required: true)
    field(:lower, list_of(:number), required: true)
  end

  field :reporting_covariances, list_of(:object), required: true do
    field(:epoch, :map, required: true)
    field(:state, list_of(:number), required: true)
    field(:lower, list_of(:number), required: true)
  end

  field(:configuration, :map, required: true)
  field(:convergence, list_of(:map), required: true)
  field(:statistics, list_of(:map), required: true)

  field :summary, :object, required: true do
    field(:observations_available, :integer, required: true)
    field(:observations_used, :integer, required: true)
    field(:solve_states, :list, required: true)
    field(:sensors, :list, required: true)
    field(:data_types, :list, required: true)
  end

  field(:inputs, list_of(:map), required: true)

  field :references, :object, required: true do
    field(:residuals, :string, required: true)
  end

  field(:outcome, :map, required: true)
end
