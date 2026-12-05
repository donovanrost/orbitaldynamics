defmodule OrbitalDynamics.Contracts.ValidationPolicyContracts do
  @moduledoc false

  # The tolerance-policy and backend-acceptance validators moved into their specs
  # (`Orbital.Assurance.ModelValidation.TolerancePolicySpec`,
  # `Orbital.Astro.Propagators.BackendAcceptancePolicySpec`). Only the level vocabulary stays, for
  # the legacy JSON-schema builders and subsystem capabilities (C6 removes it).
  def level_names, do: Orbital.Assurance.ModelValidation.capabilities().validation_levels
end
