defmodule Orbital.Ccsds do
  @moduledoc """
  Reads CCSDS Orbit Parameter, Orbit Mean-elements and Orbit Ephemeris Messages.
  KVN and XML share a grammar. Data blocks follow table order, while individual
  keywords within a block may appear in any order.
  """
  alias Orbital.Ccsds.Odm.Codec
  def decode(bytes, _opts \\ []), do: Codec.decode(bytes, nil, false)
  def decode_ndm(bytes, _opts \\ []), do: Codec.decode(bytes, nil, true)
end
