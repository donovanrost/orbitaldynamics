defmodule Orbital.Astro.Environment.Ephemeris.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_astro), ~c"ephemeris_v1"), 0)
  end

  def batch(_, _), do: :erlang.nif_error(:not_loaded)
end
