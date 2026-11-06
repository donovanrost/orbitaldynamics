defmodule OrbitalWorkbenchWeb.UserSocket do
  use Phoenix.Socket

  channel "runs", OrbitalWorkbenchWeb.RunsChannel

  # The workbench is a single-user local demo; every browser tab may connect.
  @impl true
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl true
  def id(_socket), do: nil
end
