defmodule Orbital.DataStorage.Native do
  @moduledoc false
  @on_load :load

  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_data_storage), ~c"recorder_v1"), 0)
  end

  def apply_series(initial, capacity, changes) when byte_size(changes) <= 256 * 16,
    do: series(initial, capacity, changes)

  def apply_series(initial, capacity, changes), do: series_dirty(initial, capacity, changes)

  def apply_ledger(inputs, prefix) do
    # Probe conversion on the executing worker. Rounding both 64-bit limbs
    # separately loses the low bit just beyond this binary64 midpoint.
    probe = :erlang.float(Integer.pow(2, 116) + Integer.pow(2, 63) + 1)
    ledger(inputs, prefix, probe)
  end

  def ledger(_, _, _), do: :erlang.nif_error(:not_loaded)
  def series_dirty(_, _, _), do: :erlang.nif_error(:not_loaded)
  def series(_, _, _), do: :erlang.nif_error(:not_loaded)
end
