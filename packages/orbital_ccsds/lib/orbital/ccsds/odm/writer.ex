defmodule Orbital.Ccsds.Odm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{Number, ParseError}
  alias Orbital.Ccsds.Odm.Fields
  alias Orbital.Ccsds.{Oem.Builder, Ndm.Batch}

  import Orbital.Ccsds.Syntax.Writer

  @wrappers %{
    state: "stateVector",
    mean: "meanElements",
    keplerian: "keplerianElements",
    spacecraft: "spacecraftParameters",
    tle: "tleParameters",
    maneuver: "maneuverParameters",
    covariance: "covarianceMatrix",
    user: "userDefinedParameters",
    samples: "data"
  }
  @header_keys ~w(CLASSIFICATION CREATION_DATE ORIGINATOR MESSAGE_ID)

  def write(type, msg, opts, mode \\ :document) do
    format = Keyword.get(opts, :format, :kvn)
    version = Keyword.get(opts, :version, msg.header.version)
    unless format in [:kvn, :xml], do: ParseError.fail(:invalid_value, nil, "format")
    unless version in ["2.0", "3.0"], do: ParseError.fail(:unsupported_version, nil, version)

    validator = if type == :oem, do: Builder, else: Orbital.Ccsds.Odm.Builder
    validator.validate_model(type, msg.segments, %{msg.header | version: version})

    h = msg.header

    head = header(h, format, version)
    segments = Enum.map(msg.segments, &segment(type, &1, format, version))
    Orbital.Ccsds.Ndm.Envelope.write(type, version, format, head, segments, mode)
  end

  def header(h, format, version) do
    header = Orbital.Ccsds.Ndm.Fields.header_fields(h)
    [comments(h.comments, format), fields(header, @header_keys, format, version)]
  end

  defp segment(type, s, format, v) do
    meta = [
      comments(s.comments[:metadata] || [], format),
      fields(s.metadata, Fields.keys(type, :metadata), format, v)
    ]

    data =
      Enum.map(Fields.blocks(type) -- [:header, :metadata], fn group ->
        block(type, s, group, format, v)
      end)

    case {format, type} do
      {:xml, _} -> wrap("segment", [wrap("metadata", meta), wrap("data", data)])
      {:kvn, :oem} -> ["META_START\n", meta, "META_STOP\n", data]
      _ -> [meta, data]
    end
  end

  defp block(:oem, s, :state, format, _v) do
    [
      comments(s.comments[:samples] || [], format),
      Enum.map(Tuple.to_list(s.states.batches), fn batch ->
        for i <- 0..(batch.count - 1) do
          tag = Batch.tag(batch, i)
          state_line(format, tag, Batch.values(batch, i))
        end
        |> IO.iodata_to_binary()
      end)
    ]
  end

  defp block(:oem, %{covariances: %{count: 0}}, :covariance, _, _), do: []
  defp block(_, s, :covariance, _, _) when s.covariances == [], do: []

  defp block(:oem, s, :covariance, format, v) do
    matrices =
      Enum.map(Tuple.to_list(s.covariances.batches), fn batch ->
        for i <- 0..(batch.count - 1) do
          extra = Map.get(batch.extras, i, %Orbital.Ccsds.Covariance{})
          data = Batch.values(batch, i)

          group(
            :covariance,
            [
              comments(extra.comments, format),
              field("EPOCH", Batch.tag(batch, i), format, v),
              field("COV_REF_FRAME", extra.cov_ref_frame, format, v),
              covariance_values(data, extra, format, v)
            ],
            format
          )
        end
        |> IO.iodata_to_binary()
      end)

    if format == :kvn, do: ["COVARIANCE_START\n", matrices, "COVARIANCE_STOP\n"], else: matrices
  end

  defp block(type, s, :covariance, f, v) do
    Enum.map(s.covariances, fn c ->
      map =
        Fields.covariance_keys()
        |> Enum.zip(Tuple.to_list(c.values))
        |> Map.new()
        |> Map.put("EPOCH", c.epoch)
        |> Map.put("COV_REF_FRAME", c.cov_ref_frame)

      group(
        :covariance,
        [
          comments(c.comments, f),
          Enum.map(Fields.keys(type, :covariance), &field(&1, map[&1], f, v, c.units[&1]))
        ],
        f
      )
    end)
  end

  defp block(type, s, :maneuver, f, v) do
    Enum.map(s.maneuvers, fn m ->
      group(
        :maneuver,
        [comments(m.comments, f), fields(m.fields, Fields.keys(type, :maneuver), f, v)],
        f
      )
    end)
  end

  defp block(_, s, :user, f, _) do
    if s.user_defined == [] do
      []
    else
      group(
        :user,
        [
          comments(s.comments[:user] || [], f),
          Enum.map(s.user_defined, fn {name, value} ->
            if f == :xml,
              do: [
                "<USER_DEFINED parameter=\"",
                escape(name),
                "\">",
                escape(value),
                "</USER_DEFINED>\n"
              ],
              else: kvn_line(["USER_DEFINED_", name, " = ", value])
          end)
        ],
        f
      )
    end
  end

  defp block(type, s, g, f, v) do
    case s.blocks[g] do
      nil ->
        []

      map ->
        group(g, [comments(s.comments[g] || [], f), fields(map, Fields.keys(type, g), f, v)], f)
    end
  end

  defp covariance_values(data, _extra, :kvn, _v) do
    for i <- 0..5 do
      row = binary_part(data, 4 * i * (i + 1), 8 * (i + 1))
      values = for <<x::float <- row>>, do: Number.format(x)
      kvn_line(Enum.intersperse(values, " "))
    end
  end

  defp covariance_values(data, extra, :xml, v) do
    values = for <<x::float <- data>>, do: x

    Enum.zip_with(Fields.covariance_keys(), values, fn key, x ->
      field(key, x, :xml, v, extra.units[key])
    end)
  end

  for count <- [6, 9] do
    fields = Fields.keys(:oem, :state) |> tl() |> Enum.take(count)
    vars = Macro.generate_arguments(count, __MODULE__)

    pattern = for var <- vars, do: quote(do: unquote(var) :: float)

    xml =
      Enum.zip_with(fields, vars, fn key, var ->
        open = ~s(<#{key} units="#{Fields.unit(key)}">)
        close = "</#{key}>\n"
        quote do: [unquote(open), Number.roundtrip(unquote(var)), unquote(close)]
      end)

    kvn = for var <- vars, do: quote(do: [" ", Number.format(unquote(var))])

    defp state_line(:xml, tag, <<unquote_splicing(pattern)>>),
      do: ["<stateVector>\n<EPOCH>", tag, "</EPOCH>\n", unquote_splicing(xml), "</stateVector>\n"]

    defp state_line(:kvn, tag, <<unquote_splicing(pattern)>>) do
      line = [tag, unquote_splicing(kvn)]
      if IO.iodata_length(line) > 254, do: ParseError.fail(:invalid_line, nil, "KVN")
      [line, "\n"]
    end
  end

  defp group(_, body, :kvn), do: body
  defp group(g, body, :xml), do: wrap(Map.fetch!(@wrappers, g), body)

  defp fields(map, keys, f, v) do
    if key = Enum.find(Map.keys(map), &(&1 not in keys)),
      do: ParseError.fail(:unknown_keyword, nil, key)

    Enum.map(keys, &field(&1, map[&1], f, v))
  end

  defp field(key, value, f, v), do: field(key, value, f, v, Fields.unit(key))
  defp field(_, nil, _, _, _), do: []

  defp field(key, value, f, v, unit) do
    text =
      cond do
        not is_number(value) -> value
        f == :xml -> Number.roundtrip(value)
        true -> Number.format(value)
      end

    Fields.value(key, text, nil, nil, v)

    if f == :kvn,
      do: kvn_line([key, " = ", text, if(unit, do: [" [", unit, "]"], else: [])]),
      else: [
        "<",
        key,
        if(unit, do: [" units=\"", unit, "\""], else: []),
        ">",
        escape(text),
        "</",
        key,
        ">\n"
      ]
  end

  defp comments(list, f),
    do:
      Enum.map(list, fn text ->
        if f == :kvn,
          do: kvn_line(["COMMENT ", text]),
          else: ["<COMMENT>", escape(text), "</COMMENT>\n"]
      end)
end
