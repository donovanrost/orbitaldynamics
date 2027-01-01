defmodule Orbital.Resources.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_resources), ~c"resources_v1"), 0)
  end

  def project(_, _), do: :erlang.nif_error(:not_loaded)
  def project_dirty(_, _), do: :erlang.nif_error(:not_loaded)
  def series(_, _, _), do: :erlang.nif_error(:not_loaded)
  def series_dirty(_, _, _), do: :erlang.nif_error(:not_loaded)
end
