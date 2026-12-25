defmodule Orbital.Ccsds.Tdm.Decoder do
  @moduledoc """
  Incremental tracking decoder for push sources. Pass the returned decoder and
  accumulator to each successive call and finish once at end of input.

  The sink takes an event and the accumulator and returns the next accumulator.
  Events are `{:header, header}`, `{:segment, index, segment}` (validated metadata
  with no observations), `{:observations, index, triples}` and
  `{:segment_end, index, data_comments}`. Indices start at zero. Events describe
  a prefix until finish succeeds. A later failure cannot undo sink side effects.
  """
  alias Orbital.Ccsds.{Ndm, Tdm.Kvn, Tdm.Xml}
  @doc "Select :format (:auto, :kvn or :xml) and positive :batch_size (default 1024)."
  def new(opts \\ []), do: Ndm.Decoder.new(opts, Kvn, %{"tdm" => {:tdm, Xml}}, &Xml.shortcut/5)
  defdelegate feed(decoder, chunk, acc, sink), to: Ndm.Decoder
  defdelegate finish(decoder, acc, sink), to: Ndm.Decoder
end
