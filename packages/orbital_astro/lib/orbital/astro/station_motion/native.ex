defmodule Orbital.Astro.StationMotion.Native do
  @moduledoc "Optional ocean-loading kernel. Load the built library before selecting :native."
  @nifs [phases: 3, sum: 2, loaded: 0]
  def loaded, do: :erlang.nif_error(:ocean_loading_not_loaded)

  def available? do
    loaded()
  rescue
    ErlangError -> false
  end

  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def phases(_, _, _), do: :erlang.nif_error(:ocean_loading_not_loaded)
  def sum(_, _), do: :erlang.nif_error(:ocean_loading_not_loaded)
end
