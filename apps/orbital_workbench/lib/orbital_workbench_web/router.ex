defmodule OrbitalWorkbenchWeb.Router do
  use OrbitalWorkbenchWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", OrbitalWorkbenchWeb do
    pipe_through :api

    get "/workspace", ApiController, :workspace
    get "/runs/:id", ApiController, :show_run
    post "/studies", ApiController, :create_study
    put "/studies/:id", ApiController, :update_study
    post "/missions", ApiController, :create_mission
    put "/missions/:id/document", ApiController, :update_mission_document
    post "/studies/:id/convert", ApiController, :convert_study
    get "/studies/:id/runs", ApiController, :run_history
    post "/studies/:id/runs", ApiController, :start_run
    post "/spacecraft", ApiController, :create_spacecraft
    put "/spacecraft/:id", ApiController, :update_spacecraft
    post "/spacecraft/:id/duplicate", ApiController, :duplicate_spacecraft
    put "/spacecraft/:id/assembly", ApiController, :save_assembly
    post "/spacecraft/:id/build_from_parts", ApiController, :build_from_parts
    post "/spacecraft/:id/preview_parts", ApiController, :preview_parts
    post "/components/options", ApiController, :component_options
    get "/components/:id", ApiController, :show_component
    post "/spacecraft/:id/allocate_mass", ApiController, :allocate_mass
    post "/components", ApiController, :create_component
    put "/components/:id", ApiController, :update_component
    post "/components/:id/duplicate", ApiController, :duplicate_component
    delete "/components/:id", ApiController, :delete_component
    match :*, "/*path", ApiController, :not_found
  end

  scope "/", OrbitalWorkbenchWeb do
    pipe_through :browser

    get "/runs/:id/artifacts/:type", ArtifactController, :download
    # Client-side routes (/, /runs/:id, …) all load the workbench app.
    get "/*path", PageController, :index
  end
end
