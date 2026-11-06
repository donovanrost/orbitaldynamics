defmodule OrbitalWorkbenchWeb.ArtifactController do
  use OrbitalWorkbenchWeb, :controller
  alias OrbitalWorkbench.Workbench

  def download(conn, %{"id" => id, "type" => type}) when type in ["inputs", "report"] do
    run = Workbench.get_run!(id)
    path = Path.join(Workbench.run_directory(run.id), "#{type}.json")

    if File.regular?(path) do
      send_download(conn, {:file, path},
        filename: "#{run.id}-#{type}.json",
        content_type: "application/json"
      )
    else
      send_resp(conn, 404, "Artifact is not available yet")
    end
  end

  def download(conn, _), do: send_resp(conn, 404, "Unknown artifact")
end
