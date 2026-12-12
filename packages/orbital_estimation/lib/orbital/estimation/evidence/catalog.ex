defmodule Orbital.Estimation.Evidence.Catalog do
  @moduledoc "Orbit determination evidence contracts."
  @behaviour Orbital.Artifact.Catalog
  alias Orbital.Estimation.Evidence.{Solution, Residuals, FilterHistory}
  @impl true
  def contract_modules, do: [Solution, Residuals, FilterHistory]
end
