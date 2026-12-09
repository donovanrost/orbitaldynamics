defmodule Orbital.Ccsds.Ndm.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Header, Epoch, ParseError}

  def require_fields(values, keys, line) do
    Enum.each(keys, fn key ->
      if is_nil(values[key]), do: ParseError.fail(:missing_keyword, line, key)
    end)
  end

  def check_epoch(text, scale, line, key) do
    case is_binary(text) && Epoch.parts(text, scale) do
      {:ok, {whole, fraction, leap}} ->
        {whole, !leap, trim_fraction(fraction, byte_size(fraction))}

      _ ->
        ParseError.fail(:invalid_epoch, line, key)
    end
  end

  defp trim_fraction(_, 0), do: ""

  defp trim_fraction(digits, size) do
    if :binary.at(digits, size - 1) == ?0,
      do: trim_fraction(digits, size - 1),
      else: binary_part(digits, 0, size)
  end

  def header(v, version, comments, line) do
    require_fields(v, ~w(CREATION_DATE ORIGINATOR), line)
    check_epoch(v["CREATION_DATE"], "UTC", line, "CREATION_DATE")

    %Header{
      version: version,
      creation_date: v["CREATION_DATE"],
      originator: v["ORIGINATOR"],
      classification: v["CLASSIFICATION"],
      message_id: v["MESSAGE_ID"],
      comments: comments
    }
  end

  def header_fields(h) do
    %{
      "CREATION_DATE" => h.creation_date,
      "ORIGINATOR" => h.originator,
      "CLASSIFICATION" => h.classification,
      "MESSAGE_ID" => h.message_id
    }
  end
end
