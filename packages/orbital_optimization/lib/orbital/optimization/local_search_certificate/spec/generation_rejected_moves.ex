defmodule Orbital.Optimization.LocalSearchCertificate.Spec.GenerationRejectedMoves do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :id, :stable_id, required: true
  field :generation_index, :integer, required: true, min: 0

  field :move, :object, required: true, closed: true do
    field :type, :string, required: true, const: "axis_step"
    field :parameter, :string, required: true, pattern: "^[A-Za-z][A-Za-z0-9_.-]*(?![\\s\\S])"
    field :direction, enum(["decrease", "increase"]), required: true
    field :delta, :number, required: true
    field :from, :number, required: true
    field :to, :number, required: true
  end

  field :reason, enum(["below_minimum_bound", "above_maximum_bound", "alternative_limit"]),
    required: true
end
