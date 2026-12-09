defmodule OrbitalConjunction.MixProject do
  use Mix.Project

  def application,
    do: [
      env: [
        artifact_catalogs: [Orbital.Conjunction.ArtifactCatalog],
        model_validation_providers: [Orbital.Conjunction.ValidationRecords]
      ]
    ]

  def project do
    [
      app: :orbital_conjunction,
      version: "0.1.0",
      elixir: "~> 1.19",
      deps: [
        {:orbital_artifact, path: "../orbital_artifact"},
        {:orbital_astro, path: "../orbital_astro"},
        {:orbital_ccsds, path: "../orbital_ccsds"},
        {:orbital_assurance, path: "../orbital_assurance"},
        {:orbital_foundation, path: "../orbital_foundation"},
        {:orbital_workspace_tools,
         path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
      ]
    ]
  end
end
