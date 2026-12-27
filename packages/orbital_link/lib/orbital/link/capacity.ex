defmodule Orbital.Link.Capacity do
  @moduledoc "Integration and recorder projection of scheduled net information rates."

  def segment(start, stop, rate),
    do: %{"starts_at_s" => start, "ends_at_s" => stop, "information_rate_bps" => rate}

  def supported_bits(segments),
    do:
      Enum.reduce(segments, 0.0, fn s, acc ->
        acc + (s["ends_at_s"] - s["starts_at_s"]) * s["information_rate_bps"]
      end)

  @doc "Project scheduled segments for one allocation. The caller owns allocation and overlap checks."
  def recorder_rows(segments, contact_id, source) do
    for s <- segments do
      rate = s["information_rate_bps"]

      unless is_number(rate) and rate >= 0 and rate <= 1.0e15,
        do: raise(ArgumentError, "recorder rate out of range")

      %{
        "contact_id" => contact_id,
        "starts_at_s" => s["starts_at_s"],
        "ends_at_s" => s["ends_at_s"],
        "rate_bit_s" => rate,
        "efficiency" => 1.0,
        "source" => source
      }
    end
  end
end
