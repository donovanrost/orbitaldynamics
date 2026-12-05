defmodule OrbitalDynamics.Contracts.ContactAllocationCapabilityContext do
  @moduledoc false

  def contact_allocation_capabilities do
    OrbitalDynamics.Communications.ContactAllocation.capabilities()
  end

  def contact_allocation_model_limits do
    OrbitalDynamics.Communications.ContactAllocation.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end

  def contact_allocation_provider_reservation_request_statuses do
    OrbitalDynamics.Communications.ContactAllocation.capabilities()
    |> Map.fetch!(:provider_reservation_request_statuses)
  end
end
