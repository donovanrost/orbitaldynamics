defmodule OrbitalWorkbenchWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  SQLite sandbox tests run synchronously. The test pool has one connection so
  each test's transaction rolls back before the next checkout. Stop processes
  that use the Repo before their test ends.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint OrbitalWorkbenchWeb.Endpoint

      use OrbitalWorkbenchWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import OrbitalWorkbenchWeb.ConnCase
    end
  end

  setup tags do
    OrbitalWorkbench.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
