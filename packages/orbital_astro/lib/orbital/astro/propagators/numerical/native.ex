defmodule Orbital.Astro.Propagators.Numerical.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_astro), ~c"numerical_v1"), 0)
  end

  def propagate(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def interpolate(_, _), do: :erlang.nif_error(:not_loaded)
end
