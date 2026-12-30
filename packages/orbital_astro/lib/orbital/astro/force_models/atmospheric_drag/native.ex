defmodule Orbital.Astro.ForceModels.AtmosphericDrag.Native do
  @moduledoc false
  @on_load :load

  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_astro), ~c"surface_forces_v1"), 0)
  end

  def drag_terms(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
