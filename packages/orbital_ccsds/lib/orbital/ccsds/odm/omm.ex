defmodule Orbital.Ccsds.Omm do
  @moduledoc "A CCSDS OMM message in native units."
  alias Orbital.Ccsds.Odm.Codec
  defstruct header: %Orbital.Ccsds.Header{}, segments: [], deviations: [], implied: %{}

  @doc """
  Read one strict KVN or XML message. With `profile: :gp_producer`, explicit
  blanks in the header and object identifiers and leading-dot KVN numbers
  are reported in `deviations`. Missing keywords remain errors.
  """
  def decode(bytes, opts \\ []), do: Codec.decode(bytes, :omm, opts)

  @doc "Decode a KVN sequence, XML OMM or XML NDM. Record errors retain their position."
  def decode_all(bytes, opts \\ []), do: Codec.decode_all(bytes, opts)

  @doc "Decode a nonempty array of typed CelesTrak GP JSON records."
  def decode_gp_json(bytes, opts \\ []), do: Orbital.Ccsds.Odm.GpJson.decode(bytes, opts)

  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:omm, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:omm, msg, opts, true)
end
