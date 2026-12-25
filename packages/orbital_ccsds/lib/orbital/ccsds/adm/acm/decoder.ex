defmodule Orbital.Ccsds.Acm.Decoder do
  @moduledoc "Incremental ACM decoder. Events describe a prefix until finish succeeds."
  alias Orbital.Ccsds.{Ndm, Acm.Codec}
  @doc "Select :format (:auto, :kvn or :xml) and positive :batch_size (default 1024)."
  def new(opts \\ []), do: Ndm.Decoder.new(opts, Codec, %{"acm" => {:acm, Codec}}, nil)
  defdelegate feed(decoder, chunk, acc, sink), to: Ndm.Decoder
  defdelegate finish(decoder, acc, sink), to: Ndm.Decoder
end

defmodule Orbital.Ccsds.Acm.Codec do
  @moduledoc false
  use Orbital.Ccsds.Ndm.Comprehensive.Codec, Orbital.Ccsds.Acm.Fields
end
