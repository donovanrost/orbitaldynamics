defmodule Orbital.Ccsds.Ndm.Comprehensive.Codec do
  @moduledoc false
  # Bind the family only at the entry points of the incremental core.
  defmacro __using__(fields) do
    quote do
      alias Orbital.Ccsds.Ndm.Comprehensive.{Kvn, Xml}
      @config unquote(fields).config()
      @containers ~w(header metadata) ++
                    Keyword.values(tl(@config.sections)) ++
                    Enum.map(@config.children, fn {_, c} -> c.xml end)
      @lines Map.values(@config.lines)
      def new(size), do: Kvn.new(size, @config)
      defdelegate feed(state, chunk, acc, sink), to: Kvn
      defdelegate finish(state, acc, sink), to: Kvn
      def new(_, version, line), do: Xml.new(@config, version, line)
      def container?(tag), do: tag in @containers
      def attribute?("USER_DEFINED", "parameter", "user"), do: true

      def attribute?(tag, "units", parent),
        do: container?(parent) and parent != "user" and tag != "COMMENT" and tag not in @lines

      def attribute?(_, _, _), do: false
      defdelegate start(s, parent, tag, attrs, n), to: Xml
      defdelegate stop(s, parent, tag, text, n), to: Xml
      defdelegate metadata(b, n), to: Xml
      defdelegate finish(b, n), to: Xml
    end
  end
end
