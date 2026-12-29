defmodule Orbital.Resources.ResourceStateTrace.Energy do
  @moduledoc false

  defmodule Native do
    @moduledoc false
    @on_load :load
    def load do
      :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_resources), ~c"energy_v1"), 0)
    end

    def series(_, _, _), do: :erlang.nif_error(:not_loaded)
    def series_dirty(_, _, _), do: :erlang.nif_error(:not_loaded)
  end

  def trace(_, _, <<>>), do: <<>>

  def trace(initial, capacity, deltas) when byte_size(deltas) <= 256 * 8,
    do: Native.series(initial, capacity, deltas)

  def trace(initial, capacity, deltas), do: Native.series_dirty(initial, capacity, deltas)
end
