defmodule Orbital.Link.Optical.Native do
  @moduledoc false
  @on_load :load
  def load, do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_link), ~c"optical"), 0)
  def prepare(_), do: :erlang.nif_error(:not_loaded)
  def counting(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def evaluate(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
