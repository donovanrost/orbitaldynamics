defmodule OrbitalWorkspace.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_workspace,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: [],
      workspace: [type: :workspace],
      deps: [{:workspace, "~> 0.3.2", runtime: false}]
    ]
  end
end
