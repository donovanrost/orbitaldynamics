defmodule OrbitalDynamics.DistributedPeer do
  @moduledoc false

  import ExUnit.Assertions

  def await_launch(supervisor, deadline) do
    {:messages, messages} = :erpc.call(node(supervisor), Process, :info, [supervisor, :messages])

    unless Enum.any?(messages, &match?({:"$gen_call", _, {:start_task, _, _, _}}, &1)) do
      assert System.monotonic_time(:millisecond) < deadline
      await_launch(supervisor, deadline)
    end
  end

  def start_peer do
    with {:ok, stop_node?} <- ensure_distributed_node(),
         {:ok, peer, peer_node} <- start_peer_node() do
      case prepare_peer(peer, peer_node) do
        :ok ->
          {:ok, peer, peer_node, fn -> if stop_node?, do: Node.stop() end}

        {:error, reason} ->
          stop_peer(peer)
          if stop_node?, do: Node.stop()
          {:skip, reason}
      end
    else
      {:error, reason} -> {:skip, reason}
      {:skip, reason} -> {:skip, reason}
    end
  end

  defp ensure_distributed_node do
    if Node.alive?() do
      {:ok, false}
    else
      node_name = :"orbital_dynamics_test_#{System.unique_integer([:positive])}"

      case Node.start(node_name, :shortnames) do
        {:ok, _pid} -> {:ok, true}
        {:error, reason} -> {:skip, reason}
      end
    end
  catch
    :exit, reason -> {:skip, reason}
  end

  defp start_peer_node do
    peer_name = :"orbital_dynamics_peer_#{System.unique_integer([:positive])}"

    case :peer.start_link(%{name: peer_name, connection: :standard_io}) do
      {:ok, peer, peer_node} -> {:ok, peer, peer_node}
      {:error, reason} -> {:error, reason}
    end
  catch
    :exit, reason -> {:error, reason}
  end

  defp prepare_peer(peer, peer_node) do
    # Distribution can be unavailable on a host (e.g. the short hostname resolves to an address
    # peers cannot reach); skip rather than crash, as for the other distribution prerequisites.
    if Node.connect(peer_node) do
      :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])

      case :peer.call(peer, Application, :ensure_all_started, [:orbital_dynamics]) do
        {:ok, _apps} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, {:node_connect_failed, peer_node}}
    end
  rescue
    error in ErlangError -> {:error, error.original}
  catch
    :exit, reason -> {:error, reason}
  end

  def stop_peer(peer) do
    :peer.stop(peer)
  catch
    :exit, _reason -> :ok
  end
end
