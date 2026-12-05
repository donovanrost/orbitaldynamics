defmodule OrbitalPropagatorsNx.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_propagators_nx,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: ["cmd ../../tools/gate orbital_propagators_nx"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      # Read by OrbitalDynamics.Propagators.Registry from every loaded application.
      env: [
        model_validation_providers: [OrbitalDynamics.Propagators.NxValidationRecords],
        propagator_backends: [
          [
            name: "two_body_nx",
            module: OrbitalDynamics.Propagators.TwoBodyNx,
            validation_id: "propagator.two_body_nx",
            acceptance_tier: "experimental_accelerator",
            package: "nx"
          ],
          [
            name: "two_body_nx_compiled",
            module: OrbitalDynamics.Propagators.TwoBodyNxCompiled,
            validation_id: "propagator.two_body_nx",
            acceptance_tier: "experimental_accelerator",
            package: "nx"
          ],
          [
            name: "two_body_exla_cpu",
            module: OrbitalDynamics.Propagators.TwoBodyExlaCpu,
            validation_id: "propagator.two_body",
            acceptance_tier: "experimental_accelerator",
            package: "exla"
          ],
          [
            name: "j2_exla_cpu",
            module: OrbitalDynamics.Propagators.J2ExlaCpu,
            validation_id: "propagator.j2",
            acceptance_tier: "experimental_accelerator",
            package: "exla"
          ]
        ]
      ]
    ]
  end

  def cli do
    [preferred_envs: ["test.fast": :test]]
  end

  defp deps do
    [
      {:exla, "~> 0.11", optional: true},
      {:nx, "~> 0.11"},
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
