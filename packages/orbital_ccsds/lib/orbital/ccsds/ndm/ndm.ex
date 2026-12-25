defmodule Orbital.Ccsds.Ndm do
  @moduledoc "An ordered XML combined instantiation, with its own optional identifier and comments."
  defstruct message_id: nil, comments: [], messages: []
end

defmodule Orbital.Ccsds.Ndm.Collection do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, ParseError}
  import Orbital.Ccsds.Syntax.Writer
  import Bitwise

  # Each bit represents a common target. The last two are unverified
  # combinations and can never be selected with an explicit schema hint.
  @current [opm: "3.0", omm: "3.0", oem: "3.0", ocm: "3.0", tdm: "2.0"]
  @modern @current ++ [apm: "2.0", aem: "2.0", acm: "2.0"]
  @editions [
    {1, [opm: "2.0", omm: "2.0", oem: "2.0", apm: "1.0", aem: "1.0", tdm: "2.0", cdm: "1.0"]},
    {2, @current ++ [apm: "1.0", aem: "1.0", cdm: "1.0"]},
    {4, @modern ++ [cdm: "1.0"]},
    {8, @modern ++ [cdm: "2.0"]},
    {16, [tdm: "1.0"]}
  ]
  @targets (for {bit, pairs} <- @editions, pair <- pairs, reduce: %{} do
              acc -> Map.update(acc, pair, bit, &bor(&1, bit))
            end)
  @schemas %{"2.0.0" => 1, "3.0.0" => 2, "4.0.0" => 4}

  def write(%Ndm{messages: [_ | _] = messages, comments: comments} = doc, opts, writer)
      when is_list(comments) and is_list(messages) do
    unless Keyword.get(opts, :format, :xml) == :xml and
             Keyword.drop(opts, [:format, :schema]) == [],
           do: ParseError.fail(:invalid_option, nil, "format")

    {mask, url} = schema(Keyword.get(opts, :schema))
    id = if is_nil(doc.message_id), do: [], else: element("MESSAGE_ID", doc.message_id)
    notes = Enum.map(comments, &element("COMMENT", &1))
    members = members(messages, 1, mask, writer)
    Ndm.Envelope.collection(url, [id, notes, members])
  end

  def write(_, _, _), do: ParseError.fail(:invalid_value, nil, "ndm")

  defp schema(nil), do: {31, nil}

  defp schema({edition, url}) when is_map_key(@schemas, edition) and is_binary(url) and url != "",
    do: {@schemas[edition], text!(url, "schema", :xml)}

  defp schema(edition) when is_map_key(@schemas, edition) do
    major = String.trim_trailing(edition, ".0.0")

    {@schemas[edition],
     "https://sanaregistry.org/r/ndmxml_unqualified/ndmxml-#{edition}-master-#{major}.0.xsd"}
  end

  defp schema(_), do: ParseError.fail(:invalid_option, nil, "schema")

  defp element(tag, text), do: ["<", tag, ">", escape(text!(text, tag, :xml)), "</", tag, ">\n"]

  defp members([], _, _, _), do: []

  defp members([m | rest], i, mask, writer) do
    {bytes, next} =
      try do
        writer.(m, mask)
      rescue
        e in ParseError -> raise ParseError.member(e, i)
      end

    [bytes | members(rest, i + 1, next, writer)]
  end

  def admit(mask, type, %{header: %Orbital.Ccsds.Header{version: v}}) do
    case band(mask, Map.get(@targets, {type, v}, 0)) do
      0 -> ParseError.fail(:incompatible_versions, nil, Atom.to_string(type))
      next -> next
    end
  end

  def admit(_, _, _), do: ParseError.fail(:invalid_value, nil, "header")
end
