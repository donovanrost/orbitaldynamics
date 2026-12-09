defmodule Orbital.Ccsds.Omm do
  @moduledoc "A CCSDS OMM message in native units."
  alias Orbital.Ccsds.Odm.Codec
  defstruct header: %Orbital.Ccsds.Header{}, segments: []
  def decode(bytes, _opts \\ []), do: Codec.decode(bytes, :omm, false)
  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:omm, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:omm, msg, opts, true)
end
