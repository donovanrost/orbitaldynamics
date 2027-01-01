defmodule Orbital.Resources.ResourceStateTrace.Energy do
  @moduledoc false

  alias Orbital.Resources.Native

  def trace(_, _, <<>>), do: <<>>

  def trace(initial, capacity, deltas) when byte_size(deltas) <= 256 * 8,
    do: Native.series(initial, capacity, deltas)

  def trace(initial, capacity, deltas), do: Native.series_dirty(initial, capacity, deltas)
end
