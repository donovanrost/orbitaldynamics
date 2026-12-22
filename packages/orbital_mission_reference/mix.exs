defmodule OrbitalMissionReference.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_mission_reference,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_mission_reference"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:orbital_propulsion, path: "../orbital_propulsion"},
      {:orbital_components, path: "../orbital_components"},
      {:orbital_data_storage, path: "../orbital_data_storage"},
      {:orbital_link, path: "../orbital_link"},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_imager, path: "../orbital_imager"},
      {:orbital_transceiver, path: "../orbital_transceiver"},
      {:orbital_reflector, path: "../orbital_reflector"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
