defmodule Orbital.Ccsds.Oem do
  @moduledoc "A CCSDS OEM message in native units."
  alias Orbital.Ccsds.Odm.Codec
  defstruct header: %Orbital.Ccsds.Header{}, segments: []
  def decode(bytes, _opts \\ []), do: Codec.decode(bytes, :oem, false)
  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:oem, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:oem, msg, opts, true)
  @doc "Returns the samples from a zero-based segment index in source order."
  def states(%__MODULE__{segments: segments}, index) when is_integer(index) and index >= 0 do
    case Enum.fetch(segments, index) do
      {:ok, seg} -> {:ok, seg.samples}
      :error -> {:error, :unknown_segment}
    end
  end
end
