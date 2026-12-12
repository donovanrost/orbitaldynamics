defmodule Mix.Tasks.Orbital.Mission.ComponentFidelity do
  @shortdoc "Generate JSON and Markdown fidelity reports for the bundled component catalog"
  @moduledoc "Run mix orbital.mission.component_fidelity from orbital_mission_reference; an optional directory selects the destination."
  use Mix.Task
  alias Orbital.Components.{Catalog, Fidelity, FidelityMarkdown, FidelityReport}
  alias Orbital.MissionReference.Design

  def run(args) do
    Mix.Task.run("app.start")

    dir =
      case args do
        [] -> "../../docs"
        [path] -> path
        _ -> Mix.raise("expected at most one output directory")
      end

    {:ok, report} =
      Fidelity.catalog(
        Catalog.snapshot!(),
        Design.fidelity_declarations() ++ Orbital.Components.Catalog.Propulsion.declarations()
      )

    {:ok, _} = FidelityReport.validate(report)
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "component_fidelity_report.json"), :json.format(report))
    File.write!(Path.join(dir, "component_fidelity_report.md"), FidelityMarkdown.render(report))
  end
end
