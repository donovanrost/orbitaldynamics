defmodule OrbitalWorkbenchWeb.PageControllerTest do
  use OrbitalWorkbenchWeb.ConnCase

  test "workspace has a usable initial state before examples are seeded", %{conn: conn} do
    assert get(conn, ~p"/") |> html_response(200) =~ "Mission overview"
    assert get(conn, ~p"/studies/new") |> html_response(200) =~ "Configure a study"
  end
end
