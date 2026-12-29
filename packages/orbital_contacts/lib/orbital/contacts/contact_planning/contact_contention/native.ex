defmodule Orbital.Contacts.ContactPlanning.ContactContention.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_contacts), ~c"contention"), 0)

  def group(_rows), do: :erlang.nif_error(:not_loaded)
  def resolve(_groups, _rule, _ties), do: :erlang.nif_error(:not_loaded)
end
