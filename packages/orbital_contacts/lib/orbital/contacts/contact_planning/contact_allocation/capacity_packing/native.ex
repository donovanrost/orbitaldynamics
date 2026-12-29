defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.CapacityPacking.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_contacts), ~c"capacity"), 0)

  # Bound both decoding and ID hashing before using a normal scheduler.
  def pack([{members, selected, deferred}] = groups, default)
      when length(members) <= 8 and length(selected) <= 8 and length(deferred) <= 8 do
    if Enum.all?(members, &short_id?(elem(&1, 0))) and Enum.all?(selected, &short_id?/1) and
         Enum.all?(deferred, &short_id?/1) do
      pack_small(groups, default)
    else
      pack_batch(groups, default)
    end
  end

  def pack(groups, default), do: pack_batch(groups, default)

  defp short_id?(id), do: is_binary(id) and byte_size(id) <= 128
  defp pack_small(_groups, _default), do: :erlang.nif_error(:not_loaded)
  defp pack_batch(_groups, _default), do: :erlang.nif_error(:not_loaded)
end
