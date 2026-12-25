defmodule Orbital.Ccsds.Ndm.Comprehensive.Codec do
  @moduledoc false
  # Bind the family only at the entry points of the incremental core.
  defmacro __using__(fields) do
    quote do
      alias Orbital.Ccsds.Ndm.Comprehensive.{Kvn, Xml}
      def new(size), do: Kvn.new(size, unquote(fields).config())
      defdelegate feed(state, chunk, acc, sink), to: Kvn
      defdelegate finish(state, acc, sink), to: Kvn
      def new(_, version, line), do: Xml.new(unquote(fields).config(), version, line)
      defdelegate container?(tag), to: Xml
      defdelegate attribute?(tag, attr, parent), to: Xml
      defdelegate start(s, parent, tag, attrs, n), to: Xml
      defdelegate stop(s, parent, tag, text, n), to: Xml
      defdelegate metadata(b, n), to: Xml
      defdelegate finish(b, n), to: Xml
    end
  end
end
