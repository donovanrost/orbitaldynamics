defmodule Orbital.Ccsds.Oem.Decoder do
  @moduledoc """
  Push decoder for a single OEM. Feed arbitrary binaries, then call `finish/3`.
  A sink takes an event and the current accumulator and returns the next accumulator.
  Events describe a prefix until finish succeeds. Segment indices start at zero.

    * `{:header, header}`
    * `{:segment, index, metadata, metadata_comments}`
    * `{:comments, index, comments}` for comments attached to state data
    * `{:states, index, batch}` and `{:covariances, index, batch}` with packed NDM batches
    * `{:segment_end, index}`

  Use `Oem.History.row(kind, batch, offset)` to read a batch row.
  """
  alias Orbital.Ccsds.{Ndm, Oem.Kvn, Oem.Xml}
  @doc "Select :format (:auto, :kvn or :xml) and positive :batch_size (default 1024)."
  def new(opts \\ []), do: Ndm.Decoder.new(opts, Kvn, %{"oem" => {:oem, Xml}}, &Xml.shortcut/5)
  defdelegate feed(decoder, chunk, acc, sink), to: Ndm.Decoder
  defdelegate finish(decoder, acc, sink), to: Ndm.Decoder
end
