defmodule OrbitalDynamics.StudyRunner.ManifestLint do
  @moduledoc """
  Lints a study manifest file without running the study.

  The manifest must load (`OrbitalDynamics.Study.Manifest.from_file/1`) and its
  study and run options must pass `OrbitalDynamics.StudyRunner.validate_run_inputs/2`.
  The result is a JSON-serializable `study_manifest_lint.v1` report with stable
  error codes and paths for CLI and integration tooling.
  """

  alias OrbitalDynamics.Study.Manifest
  alias OrbitalDynamics.StudyRunner

  @doc "Validates the manifest at `path` and returns its lint report."
  def report(path) when is_binary(path) do
    base_report = Manifest.lint_report_base()

    case Manifest.from_file(path) do
      {:ok, manifest} ->
        case StudyRunner.validate_run_inputs(manifest.study, manifest.run_opts) do
          :ok ->
            Map.merge(base_report, %{
              "manifest" => manifest_metadata(manifest, path),
              "status" => "pass",
              "study_id" => to_string(manifest.study.id),
              "scenario_count" => length(manifest.study.scenarios),
              "outputs" => Enum.map(manifest.study.outputs, &Atom.to_string/1),
              "error_count" => 0,
              "warning_count" => 0,
              "errors" => [],
              "warnings" => []
            })

          {:error, reason} ->
            Map.merge(base_report, %{
              "manifest" => manifest_metadata(manifest, path),
              "status" => "fail",
              "study_id" => to_string(manifest.study.id),
              "scenario_count" => length(manifest.study.scenarios),
              "outputs" => Enum.map(manifest.study.outputs, &Atom.to_string/1),
              "error_count" => 1,
              "warning_count" => 0,
              "errors" => [Manifest.lint_error(reason)],
              "warnings" => []
            })
        end

      {:error, reason} ->
        Map.merge(base_report, %{
          "manifest" => %{"path" => path},
          "status" => "fail",
          "study_id" => nil,
          "scenario_count" => nil,
          "outputs" => [],
          "error_count" => 1,
          "warning_count" => 0,
          "errors" => [Manifest.lint_error(reason)],
          "warnings" => []
        })
    end
  end

  defp manifest_metadata(manifest, path) do
    case Keyword.get(manifest.run_opts, :manifest, %{})[:sha256] do
      nil -> %{"path" => path}
      sha256 -> %{"path" => path, "sha256" => sha256}
    end
  end
end
