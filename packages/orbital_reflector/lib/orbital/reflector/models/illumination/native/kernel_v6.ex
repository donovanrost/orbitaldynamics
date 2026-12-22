defmodule Orbital.Reflector.Models.Illumination.Native.KernelV6 do
  @moduledoc false

  # BEAM checks the module name before installing any NIF. An old library
  # cannot replace these entry points with a decoder for a different layout.
  @nifs [
    screen: 4,
    search: 3,
    evaluate_one: 3,
    evaluate_indexed: 3,
    classify_interval: 2,
    abi_version: 0
  ]
  def screen(_source, _params, _sites, _first), do: :erlang.nif_error(:nif_not_loaded)
  def search(_source, _controls, _work), do: :erlang.nif_error(:nif_not_loaded)
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)
  def classify_interval(_block, _sites), do: :erlang.nif_error(:nif_not_loaded)
  def evaluate_one(_states, _sites, _work), do: :erlang.nif_error(:nif_not_loaded)
  def evaluate_indexed(_states, _sites, _work), do: :erlang.nif_error(:nif_not_loaded)
end
