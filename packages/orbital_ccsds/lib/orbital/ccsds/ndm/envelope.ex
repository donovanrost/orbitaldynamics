defmodule Orbital.Ccsds.Ndm.Envelope do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Writer
  @declaration "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
  @namespace " xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\""

  def collection(location, content) do
    hint =
      if location, do: [" xsi:noNamespaceSchemaLocation=\"", escape(location), "\""], else: []

    [@declaration, "<ndm", @namespace, hint, ">\n", content, "</ndm>\n"]
  end

  def write(type, version, format, head, segments, mode) do
    tag = Atom.to_string(type)
    id = "CCSDS_#{String.upcase(tag)}_VERS"

    case format do
      :kvn ->
        [kvn_line([id, " = ", version]), head, segments]

      :xml ->
        opening = if mode == :document, do: [@declaration, "<", tag, @namespace], else: ["<", tag]

        [
          opening,
          " id=\"",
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
