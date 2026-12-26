defmodule Mix.Tasks.OrbitalDynamics.Schema.Publish do
  @moduledoc "Publishes the distribution. Pass --check to verify the committed bytes."
  use Mix.Task
  @shortdoc "Build or check the offline JSON Schema distribution"
  @requirements ["app.config"]

  def run(args) do
    {opts, []} = OptionParser.parse!(args, strict: [check: :boolean, directory: :string])

    unless Mix.env() == :test,
      do: Mix.raise("publication requires MIX_ENV=test for the full catalogue")

    directory = Keyword.get(opts, :directory, Path.expand("../orbital_fixtures/schemas"))
    OrbitalDynamics.Schema.Distribution.publish!(directory, opts[:check] == true)
  end
end
