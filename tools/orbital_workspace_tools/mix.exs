defmodule OrbitalWorkspaceTools.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_workspace_tools,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: false,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: []
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
