defmodule Orbital.Ccsds.Omm.GpWriter do
  @moduledoc """
  Fixed-layout SGP4 OMM sequence encoder for validated scalar rows.
  Prepare once per header. Wrap the concatenated members with the returned
  opening and closing bytes. KVN needs no wrapper.
  """
  alias Orbital.Ccsds.{Header, Number, ParseError}
  alias Orbital.Ccsds.Ndm.Envelope
  alias Orbital.Ccsds.Odm.{Builder, Fields, Writer}
  import Orbital.Ccsds.Syntax.Writer

  @doc "Validate and cache the repeated message envelope."
  def prepare(%Header{version: v} = header, format)
      when v in ["2.0", "3.0"] and format in [:xml, :kvn] do
    Builder.validate_header(header)
    head = Writer.header(header, format, v)
    body = Envelope.write(:omm, v, format, head, [0], :member)
    envelope = if format == :xml, do: split(Envelope.collection(nil, [0])), else: {"", ""}
    {prefix, suffix} = split(body)
    {:ok, {format, prefix, suffix}, envelope}
  rescue
    e in ParseError -> {:error, e}
  end

  # NUL is excluded from both encodings, so the marker is unambiguous.
  defp split(data) do
    [left, right] = :binary.split(IO.iodata_to_binary(data), <<0>>)
    {left, right}
  end

  @doc """
  Encode a member from validated metadata, mean elements and TLE parameters
  in CCSDS field order. The set and revolution numbers may be nil in 3.0.
  """
  def member(plan, metadata, mean, tle)

  @groups [
    {"metadata", ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME TIME_SYSTEM MEAN_ELEMENT_THEORY)},
    {"meanElements",
     ~w(EPOCH MEAN_MOTION ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER MEAN_ANOMALY)},
    {"tleParameters",
     ~w(EPHEMERIS_TYPE CLASSIFICATION_TYPE NORAD_CAT_ID ELEMENT_SET_NO REV_AT_EPOCH BSTAR MEAN_MOTION_DOT MEAN_MOTION_DDOT)}
  ]
  for format <- [:xml, :kvn] do
    groups =
      for {tag, keys} <- @groups do
        vars = Macro.generate_arguments(length(keys), String.to_atom(tag))

        fields =
          for {k, x} <- Enum.zip(keys, vars) do
            unit = Fields.unit(k)

            {left, right} =
              case format do
                :xml ->
                  {"<" <> k <> if(unit, do: " units=\"" <> unit <> "\"", else: "") <> ">",
                   "</" <> k <> ">\n"}

                :kvn ->
                  {k <> " = ", if(unit, do: " [" <> unit <> "]\n", else: "\n")}
              end

            value =
              cond do
                k in ~w(OBJECT_NAME OBJECT_ID CENTER_NAME REF_FRAME TIME_SYSTEM MEAN_ELEMENT_THEORY EPOCH CLASSIFICATION_TYPE) ->
                  if format == :xml, do: quote(do: xml_text(unquote(x))), else: x

                format == :kvn ->
                  quote(do: Number.format(unquote(x)))

                true ->
                  quote(do: Number.roundtrip(unquote(x)))
              end

            field = quote(do: [unquote(left), unquote(value), unquote(right)])

            if k in ~w(ELEMENT_SET_NO REV_AT_EPOCH),
              do: quote(do: if(is_nil(unquote(x)), do: [], else: unquote(field))),
              else: field
          end

        body = if format == :xml, do: wrap(tag, fields), else: fields
        {{:{}, [], vars}, body}
      end

    {args, body} = Enum.unzip(groups)
    body = if format == :xml, do: wrap("segment", [hd(body), wrap("data", tl(body))]), else: body

    def member({unquote(format), prefix, suffix}, unquote_splicing(args)) do
      IO.iodata_to_binary([prefix, unquote(body), suffix])
    end
  end

  # Almost all GP identifiers are short ASCII without XML delimiters.
  defp xml_text(text), do: if(safe?(text), do: text, else: escape(text))
  defp safe?(""), do: true
  defp safe?(<<x, _::binary>>) when x in [?&, ?<, ?>, ?"], do: false
  defp safe?(<<_, rest::binary>>), do: safe?(rest)
end
