defmodule Orbital.Ccsds.Odm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{Number, ParseError}
  alias Orbital.Ccsds.Odm.Fields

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

  def write(type, msg, opts) do
    format = Keyword.get(opts, :format, :kvn)
    version = Keyword.get(opts, :version, msg.header.version)
    unless format in [:kvn, :xml], do: ParseError.fail(:invalid_value, nil, "format")
    unless version in ["2.0", "3.0"], do: ParseError.fail(:unsupported_version, nil, version)
    Orbital.Ccsds.Odm.Builder.validate_model(type, msg.segments, %{msg.header | version: version})
    h = msg.header

    header =
      Map.new(
        Enum.zip(@header_keys, [h.classification, h.creation_date, h.originator, h.message_id])
      )

    head = [comments(h.comments, format), fields(header, @header_keys, format, version)]
    segments = Enum.map(msg.segments, &segment(type, &1, format, version))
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

  defp block(:oem, s, :state, format, v) do
    [
      comments(s.comments[:samples] || [], format),
      Enum.map(s.samples, fn sample ->
        unless is_tuple(sample) and tuple_size(sample) in [7, 10],
          do: ParseError.fail(:invalid_row, nil, "stateVector")

        [epoch | ns] = Tuple.to_list(sample)

        unless is_binary(epoch) and
                 match?({:ok, _}, Orbital.Ccsds.Epoch.parts(epoch, s.metadata["TIME_SYSTEM"])),
               do: ParseError.fail(:invalid_epoch, nil, "EPOCH")

        unless Enum.all?(ns, &is_number/1),
          do: ParseError.fail(:invalid_number, nil, "stateVector")

        if format == :kvn do
          kvn_line([epoch, Enum.map(ns, &[" ", Number.format(&1)])])
        else
          keys = Fields.keys(:oem, :state)
          wrap("stateVector", fields(Map.new(Enum.zip(keys, [epoch | ns])), keys, format, v))
        end
      end)
    ]
  end

  defp block(_, s, :covariance, _, _) when s.covariances == [], do: []

  defp block(:oem, s, :covariance, :kvn, v) do
    [
      "COVARIANCE_START\n",
      Enum.map(s.covariances, fn c ->
        rows =
          for i <- 0..5 do
            c.values
            |> Tuple.to_list()
            |> Enum.slice(div(i * (i + 1), 2), i + 1)
            |> Enum.map(&Number.format/1)
            |> Enum.intersperse(" ")
            |> kvn_line()
          end

        [
          comments(c.comments, :kvn),
          field("EPOCH", c.epoch, :kvn, v),
          field("COV_REF_FRAME", c.cov_ref_frame, :kvn, v),
          rows
        ]
      end),
      "COVARIANCE_STOP\n"
    ]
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
    text = if is_number(value), do: Number.format(value), else: value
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
