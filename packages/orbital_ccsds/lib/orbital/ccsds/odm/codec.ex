defmodule Orbital.Ccsds.Odm.Codec do
  @moduledoc false
  alias Orbital.Ccsds.{Opm, Omm, ParseError}
  alias Orbital.Ccsds.Odm.{Xml, Kvn, Writer}
  @types %{opm: Opm, omm: Omm}

  def decode_all(bytes, opts) do
    with {:ok, rows} <-
           reduce(bytes, opts, Xml.families(), [], fn result, acc -> [result | acc] end),
         do: {:ok, Enum.reverse(rows)}
  end

  def reduce(bytes, opts, families, acc, fun) do
    profile = profile(opts)
    unless String.valid?(bytes, :fast_ascii), do: ParseError.fail(:invalid_encoding, nil, "OMM")
    input = String.trim_leading(bytes, "\uFEFF")
    emit = fn data, acc -> fun.(result(data), acc) end

    if String.starts_with?(String.trim_leading(input), "<") do
      {:ok,
       Orbital.Ccsds.Ndm.Xml.reduce(bytes, :auto, families, &configure(&1, profile), acc, emit)}
    else
      {:ok, Kvn.reduce(input, profile, acc, emit)}
    end
  rescue
    e in ParseError -> {:error, e}
  end

  defp result({:error, _} = error), do: error
  defp result({:omm, _, _} = data), do: {:ok, message(data)}
  defp result({:omm, _, _, _} = data), do: {:ok, message(data)}
  defp result(_), do: {:error, %ParseError{reason: :unexpected_message}}

  defp profile([]), do: :strict
  defp profile(profile: :gp_producer), do: :gp_producer
  defp profile(_), do: ParseError.fail(:invalid_option, nil, "profile")
  defp configure(%{type: :omm} = s, p), do: %{s | profile: p}
  defp configure(s, _), do: s

  def decode(bytes, expected, opts \\ []) do
    profile = profile(opts)
    input = String.trim_leading(bytes, "\uFEFF")

    data =
      if String.starts_with?(String.trim_leading(input), "<"),
        do: Orbital.Ccsds.Ndm.Xml.decode(bytes, false, Xml.families(), &configure(&1, profile)),
        else: Kvn.decode(input, profile)

    if is_struct(data, Orbital.Ccsds.Oem), do: ParseError.fail(:unsupported_message, 1, :oem)
    type = elem(data, 0)

    if expected && expected != type, do: ParseError.fail(:unsupported_message, 1, type)
    {:ok, message(data)}
  rescue
    e in ParseError -> {:error, e}
  end

  defp message({:omm, h, segs}), do: %Omm{header: h, segments: segs}
  defp message({:omm, h, segs, notes}), do: %Omm{header: h, segments: segs, deviations: notes}

  defp message({type, header, segments}),
    do: struct!(Map.fetch!(@types, type), header: header, segments: segments)

  def encode(type, msg, opts, iodata?) do
    data = Writer.write(type, msg, opts)
    if iodata?, do: {:ok, data}, else: {:ok, IO.iodata_to_binary(data)}
  rescue
    e in ParseError -> {:error, e}
  end
end
