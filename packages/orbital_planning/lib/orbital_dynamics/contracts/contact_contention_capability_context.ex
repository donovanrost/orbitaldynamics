defmodule OrbitalDynamics.Contracts.ContactContentionCapabilityContext do
  @moduledoc false

  def contact_contention_report_model_limits do
    OrbitalDynamics.Communications.ContactContention.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end
end
