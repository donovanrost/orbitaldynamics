defmodule Orbital.Ccsds.Syntax.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError

  def reduce(bytes, state, handler) do
    if Regex.match?(~r/\A(?:\s+|<\?[^?]*(?:\?(?!>)[^?]*)*\?>|<!--.*?-->)*<!DOCTYPE\b/s, bytes),
      do: ParseError.fail(:invalid_xml, 1, "DOCTYPE")

    event = fn e, {_, _, line}, acc ->
      try do
        handler.(e, line, acc)
      rescue
        error in ParseError -> throw({:ccsds, error})
      catch
        kind, reason -> throw({:ccsds_callback, {kind, reason, __STACKTRACE__}})
      end
    end

    opts =
      [event_fun: event, event_state: state, external_entities: :none] ++ [:disallow_entities]

    case :xmerl_sax_parser.stream(bytes, opts) do
      {:ok, result, rest} ->
        if String.trim(IO.iodata_to_binary(rest)) != "",
          do: ParseError.fail(:invalid_xml, nil, "trailing content")

        result

      {:ccsds_callback, _, {kind, reason, trace}, _, _} ->
        :erlang.raise(kind, reason, trace)

      {:ccsds, _, %ParseError{} = e, _, _} ->
        raise e

      {_, {_, _, line}, _, _, _} ->
        ParseError.fail(:invalid_xml, line, "XML")

      _ ->
        ParseError.fail(:invalid_xml, nil, "XML")
    end
  end
end
