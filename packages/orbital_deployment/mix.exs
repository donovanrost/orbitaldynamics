defmodule OrbitalDeployment.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_deployment,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_deployment"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_propulsion, path: "../orbital_propulsion"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
