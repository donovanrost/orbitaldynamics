defmodule Orbital.Contacts.Network.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_contacts), ~c"network"), 0)

  def pack(_, _, _), do: :erlang.nif_error(:not_loaded)
  def assign(_, _, _), do: :erlang.nif_error(:not_loaded)
  def advance(_, _, _), do: :erlang.nif_error(:not_loaded)
  def unresolved(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def assigned(_, _, _), do: :erlang.nif_error(:not_loaded)
  def timeline(_, _, _), do: :erlang.nif_error(:not_loaded)
  def snapshots(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def deliver(_, _, _), do: :erlang.nif_error(:not_loaded)
  def chain(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
