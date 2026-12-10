defmodule Orbital.Reflector.Models.Illumination.Batch do
  @moduledoc false
  use GenServer
  alias Orbital.Reflector.Models.Illumination.Native

  # A node can host several independent discovery workers. Each caller owns its
  # packed input and gets back only its own rows. Never wait for a missing peer.
  def start(name \\ __MODULE__) do
    case GenServer.start(__MODULE__, [], name: name) do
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

  def run_indexed(states, sites, work) do
    case Process.whereis(__MODULE__.Indexed) do
      nil ->
        Native.KernelV4.evaluate_indexed(states, sites, work)

      pid ->
        case GenServer.call(pid, {:indexed, states, sites, work}, :infinity) do
          {:error, :invalid_native_geometry} -> raise ArgumentError, "invalid indexed geometry"
          result -> result
        end
    end
  end

  @impl true
  def init(_), do: {:ok, {[], 0}}

  @impl true
  def handle_call({:indexed, states, sites, work}, from, state) do
    n = div(byte_size(work), 12)
    enqueue({from, states, sites, work, n}, n, state)
  end

  def handle_call({states, site}, from, state) do
    n = div(byte_size(states), 48)
    enqueue({from, states, site, n}, n, state)
  end

  defp enqueue(job, rows, {pending, count}) do
    {pending, count} =
      if count + rows > 4096 do
        flush(pending)
        {[], 0}
      else
        {pending, count}
      end

    if pending == [], do: send(self(), :flush)
    {:noreply, {[job | pending], count + rows}}
  end

  @impl true
  def handle_info(:flush, {pending, _}) do
    flush(pending)
    {:noreply, {[], 0}}
  end

  defp flush([]), do: :ok
  defp flush([job]), do: reply(job)

  defp flush(pending) do
    case fused(pending) do
      {:error, _} ->
        Enum.each(pending, &reply/1)

      output ->
        Enum.reduce(pending, 0, fn job, offset ->
          {from, size} =
            case job do
              {from, _, _, n} -> {from, n * 160}
              {from, _, _, _, n} -> {from, n * 261}
            end

          GenServer.reply(from, binary_part(output, offset, size))
          offset + size
        end)
    end
  end

  defp reply({from, states, site, _}), do: GenServer.reply(from, invoke(states, site))

  defp reply({from, states, sites, work, _}) do
    GenServer.reply(from, invoke_indexed(states, sites, work))
  end

  @doc false
  def fused([{_, _, _, _, _} | _] = jobs) do
    {work, _} =
      Enum.map_reduce(jobs, {0, 0}, fn {_, states, sites, work, _}, {si, ci} ->
        ns = div(byte_size(states), 128)
        nc = div(byte_size(sites), 160)

        unless rem(byte_size(work), 12) == 0 and rem(byte_size(states), 128) == 0 and
                 rem(byte_size(sites), 160) == 0,
               do: raise(ArgumentError, "invalid indexed table")

        remapped =
          for <<s::32, c::32, p::32 <- work>>, into: <<>> do
            unless s < ns and c < nc and (p == 0xFFFFFFFF or p < ns),
              do: raise(ArgumentError, "invalid work index")

            <<s + si::32, c + ci::32, if(p == 0xFFFFFFFF, do: p, else: p + si)::32>>
          end

        {remapped, {si + ns, ci + nc}}
      end)

    states = IO.iodata_to_binary(for {_, s, _, _, _} <- jobs, do: s)
    sites = IO.iodata_to_binary(for {_, _, c, _, _} <- jobs, do: c)
    invoke_indexed(states, sites, IO.iodata_to_binary(work))
  rescue
    ArgumentError -> {:error, :invalid_native_geometry}
  end

  def fused(jobs) do
    states = IO.iodata_to_binary(for {_, row, _, _} <- jobs, do: row)
    sites = IO.iodata_to_binary(for {_, _, site, n} <- jobs, do: :binary.copy(site, n))
    invoke(states, sites)
  end

  defp invoke_indexed(states, sites, work) do
    Native.KernelV4.evaluate_indexed(states, sites, work)
  rescue
    ArgumentError -> {:error, :invalid_native_geometry}
  end

  defp invoke(states, sites) do
    Native.evaluate(states, sites)
  rescue
    ArgumentError -> {:error, :invalid_native_geometry}
  end
end
