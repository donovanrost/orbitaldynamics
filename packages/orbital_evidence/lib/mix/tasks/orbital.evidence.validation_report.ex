defmodule Mix.Tasks.Orbital.Evidence.ValidationReport do
  use Mix.Task
  @shortdoc "Generate the workspace model validation evidence and Markdown index"
  alias Orbital.Artifact.{Catalog, Encoding, SafeOutput}
  alias Orbital.Evidence.ModelReport

  @impl true
  def run([]) do
    unless Mix.Project.config()[:app] == :orbital_dynamics and Mix.env() == :test,
      do:
        Mix.raise(
          "Run with MIX_ENV=test from packages/orbital_dynamics to load all model providers."
        )

    Mix.Task.run("app.config")
    rollup = File.read!("study_results/validation_reference_fixtures.json") |> JSON.decode!()

    {:ok, report} =
      ModelReport.Sources.generate(Orbital.Assurance.ModelValidation.registry(), rollup)

    case Catalog.validate(report) do
      {:ok, _} ->
        SafeOutput.write!(
          Path.expand("../orbital_fixtures/study_results/model_validation_report.json"),
          [Encoding.canonical_json(report), "\n"] |> IO.iodata_to_binary()
        )

        SafeOutput.write!(
          Path.expand("../../docs/model_validation_report.md"),
          ModelReport.markdown(report)
        )

      {:error, details} ->
        Mix.raise(inspect(details["errors"]))
    end

    if report["status"] == "fail", do: Mix.raise("Model validation evidence failed")
  end
end
