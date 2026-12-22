defmodule Orbital.Ccsds.Cdm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Syntax.Kvn}
  alias Orbital.Ccsds.Cdm.Builder

  def decode(bytes, profile) do
    {s, line} = Kvn.reduce_ascii(bytes, profile, &token/3)
    if is_atom(s), do: ParseError.fail(:missing_keyword, 1, "CCSDS_CDM_VERS")
    Builder.finish(s, line)
  end

  defp token({:field, "CCSDS_CDM_VERS", v}, profile, line) when is_atom(profile) do
    s = Builder.new(:cdm, v, line)
    if profile == :producer, do: %{s | deviations: []}, else: s
  end

  defp token(_, profile, line) when is_atom(profile),
    do: ParseError.fail(:missing_keyword, line, "CCSDS_CDM_VERS")

  defp token({:field, key, value}, s, line) do
    Builder.field(s, key, value, nil, :kvn, line)
  end

  defp token({:comment, text}, s, _) do
    Builder.pending(s, text)
  end

  defp token({:raw, key}, _, line), do: ParseError.fail(:invalid_line, line, key)
end
