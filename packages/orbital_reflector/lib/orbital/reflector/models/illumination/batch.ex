defmodule Orbital.Reflector.Models.Illumination.Batch do
  @moduledoc false
  use GenServer
  alias Orbital.Reflector.Models.Illumination.Native

  # A node can host several independent discovery workers. Each caller owns its
  # packed input and gets back only its own rows. Never wait for a missing peer.
  def start do
    case GenServer.start(__MODULE__, [], name: __MODULE__) do
      {:ok, pid} -> pid
      {:error, {:already_started, pid}} -> pid
    end
  end

  def run(states, site) do
    case Process.whereis(__MODULE__) do
      nil -> Native.evaluate(states, site)
      pid -> GenServer.call(pid, {states, site}, :infinity)
    end
  end

  @impl true
  def init(_), do: {:ok, {[], 0}}

  @impl true
  def handle_call({states, site}, from, {pending, count}) do
    rows = div(byte_size(states), 56)

    {pending, count} =
      if count + rows > 4096 do
        flush(pending)
        {[], 0}
      else
        {pending, count}
      end

    if pending == [], do: send(self(), :flush)
    {:noreply, {[{from, states, site, rows} | pending], count + rows}}
  end

  @impl true
  def handle_info(:flush, {pending, _}) do
    flush(pending)
    {:noreply, {[], 0}}
  end

  defp flush([]), do: :ok
  defp flush([{from, states, site, _}]), do: GenServer.reply(from, invoke(states, site))

  defp flush(pending) do
    result = fused(pending)

    case result do
      {:error, _} ->
        # Isolate a malformed job. Valid siblings must get their own result.
        for {from, states, site, _} <- pending, do: GenServer.reply(from, invoke(states, site))

      output ->
        Enum.reduce(pending, 0, fn {from, _, _, n}, offset ->
          size = n * 18 * 8
          GenServer.reply(from, binary_part(output, offset, size))
          offset + size
        end)
    end
  end

  @doc false
  def fused(jobs) do
    states = IO.iodata_to_binary(for {_, row, _, _} <- jobs, do: row)
    sites = IO.iodata_to_binary(for {_, _, site, n} <- jobs, do: :binary.copy(site, n))
    invoke(states, sites)
  end

  defp invoke(states, sites) do
    Native.evaluate(states, sites)
  rescue
    ArgumentError -> {:error, :invalid_native_geometry}
  end
end
