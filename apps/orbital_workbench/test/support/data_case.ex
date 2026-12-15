defmodule OrbitalWorkbench.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  SQLite sandbox tests run synchronously. The test pool has one connection so
  each test's transaction rolls back before the next checkout. Stop processes
  that use the Repo before their test ends.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias OrbitalWorkbench.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import OrbitalWorkbench.DataCase
    end
  end

  setup tags do
    OrbitalWorkbench.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Starts a shared sandbox owner for a synchronous test.
  """
  def setup_sandbox(%{async: true}) do
    raise ArgumentError,
          "SQLite sandbox tests must run synchronously. Remove async: true from the case."
  end

  def setup_sandbox(_tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(OrbitalWorkbench.Repo, shared: true)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
