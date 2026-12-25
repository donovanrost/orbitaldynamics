defmodule Orbital.Evidence.StandardSuite do
  @moduledoc "Verified data from the independent standard suites."
  def load!(id) when id in ~w(erfa frames cara vallado geodetic),
    do: Orbital.Evidence.Truth.load!("standard_suite." <> id)

  defdelegate reference(suite), to: Orbital.Artifact.Dataset.Bundle
end
