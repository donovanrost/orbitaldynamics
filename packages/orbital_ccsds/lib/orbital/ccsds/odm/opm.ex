defmodule Orbital.Ccsds.Opm do
  @moduledoc "A CCSDS OPM message in native units."
  alias Orbital.Ccsds.Odm.Codec
  defstruct header: %Orbital.Ccsds.Header{}, segments: []
  def decode(bytes, _opts \\ []), do: Codec.decode(bytes, :opm, false)
  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:opm, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:opm, msg, opts, true)
end
