defmodule Orbital.Reflector.Models.Illumination.Native.KernelV3 do
  @moduledoc false

  # BEAM checks the module name before installing any NIF. An old library
  # cannot replace these entry points with a decoder for a different layout.
  @nifs [evaluate: 2, classify_interval: 2, abi_version: 0]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)
  def classify_interval(_block, _sites), do: :erlang.nif_error(:nif_not_loaded)
  def evaluate(_packed, _site), do: :erlang.nif_error(:nif_not_loaded)
end
