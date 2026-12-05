defmodule Orbital.Optimization.LocalSearchCertificate.Spec.Bounds do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :minimum, :number, required: true
  field :maximum, :number, required: true
end
