defmodule Mix.Tasks.OrbitalDynamics.Schema.Export do
  @moduledoc """
  Inspects one inline schema. Use `mix orbital_dynamics.schema.publish` for the distribution.

      mix orbital_dynamics.schema.export --contract campaign_plan.v2 --output tmp/plan.json
  """

  use Mix.Task
  alias OrbitalDynamics.Schema

  @shortdoc "Writes one inline artifact schema for inspection"

  @impl Mix.Task
  def run(args) do
    {opts, rest, invalid} = OptionParser.parse(args, strict: [contract: :string, output: :string])

    unless rest == [] and invalid == [],
      do: Mix.raise("invalid schema export arguments: #{inspect(rest ++ invalid)}")

    name = opts[:contract] || Mix.raise("--contract is required")
    output = opts[:output] || Mix.raise("--output is required")
    path = Schema.write_json_schema!(name, output)
    Mix.shell().info("OrbitalDynamics schema export")
    Mix.shell().info("wrote: #{path}")
  end
end
