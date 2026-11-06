defmodule OrbitalWorkbenchWeb.PageController do
  @moduledoc "Serves the single-page workbench client for every browser route."
  use OrbitalWorkbenchWeb, :controller

  def index(conn, _params) do
    conn
    |> put_layout(false)
    |> put_root_layout(false)
    |> render(:index)
  end
end
