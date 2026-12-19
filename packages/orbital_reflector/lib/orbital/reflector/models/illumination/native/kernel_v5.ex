defmodule Orbital.Reflector.Models.Illumination.Native.KernelV5 do
  @moduledoc false

  # BEAM checks the module name before installing any NIF. An old library
  # cannot replace these entry points with a decoder for a different layout.
  @nifs [
    contacts_v1: 4,
    screen: 4,
    search: 3,
    prepare: 3,
    states: 2,
    evaluate_one: 3,
    evaluate_indexed: 3,
    classify_interval: 2,
    abi_version: 0
  ]
  # Earlier v5 libraries leave this optional entry point uninstalled.
  def contacts_v1(_source, _grid, _radii, _controls), do: nil
  def prepare(_timeline, _anchors, _gravity), do: :erlang.nif_error(:nif_not_loaded)
  def screen(_source, _params, _sites, _first), do: :erlang.nif_error(:nif_not_loaded)
  def search(_source, _controls, _work), do: :erlang.nif_error(:nif_not_loaded)
  def states(_resource, _times), do: :erlang.nif_error(:nif_not_loaded)
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)
  def classify_interval(_block, _sites), do: :erlang.nif_error(:nif_not_loaded)
  def evaluate_one(_states, _sites, _work), do: :erlang.nif_error(:nif_not_loaded)
  def evaluate_indexed(_states, _sites, _work), do: :erlang.nif_error(:nif_not_loaded)
end
