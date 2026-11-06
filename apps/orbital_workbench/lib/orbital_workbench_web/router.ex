defmodule OrbitalWorkbenchWeb.Router do
  use OrbitalWorkbenchWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {OrbitalWorkbenchWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", OrbitalWorkbenchWeb do
    pipe_through :browser

    live "/", WorkbenchLive, :overview
    live "/spacecraft", WorkbenchLive, :spacecraft
    live "/studies/new", WorkbenchLive, :new_study
    live "/runs/:id", WorkbenchLive, :run
    get "/runs/:id/artifacts/:type", ArtifactController, :download
  end

  # Other scopes may use custom stacks.
  # scope "/api", OrbitalWorkbenchWeb do
  #   pipe_through :api
  # end
end
