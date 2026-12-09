defmodule Orbital.Ccsds.Ndm.Envelope do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Writer

  def write(type, version, format, head, segments) do
    id = "CCSDS_#{type |> Atom.to_string() |> String.upcase()}_VERS"

    if format == :kvn do
      [kvn_line([id, " = ", version]), head, segments]
    else
      tag = Atom.to_string(type)

      [
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<",
        tag,
        " xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" id=\"",
        id,
        "\" version=\"",
        version,
        "\">\n",
        wrap("header", head),
        wrap("body", segments),
        "</",
        tag,
        ">\n"
      ]
    end
  end
end
