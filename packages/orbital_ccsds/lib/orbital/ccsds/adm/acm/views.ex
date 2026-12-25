defmodule Orbital.Ccsds.Acm.Views do
  @moduledoc false
  alias Orbital.Ccsds.{Acm.Fields, Adm.Attitude, Epoch}

  def epoch(msg, tag) when is_binary(tag), do: Epoch.instant(tag, msg.metadata["TIME_SYSTEM"])

  def epoch(msg, tag) when is_number(tag) do
    with {:ok, origin} <- epoch(msg, msg.metadata["EPOCH_TZERO"]),
         do: {:ok, Orbital.Foundation.Epoch.add(origin, tag)}
  end

  def attitudes(msg, i) do
    with {:ok, b} <- select(msg.attitudes, i), do: Attitude.acm(b, msg.metadata["TIME_SYSTEM"])
  end

  def covariances(msg, i) do
    with {:ok, b} <- select(msg.covariances, i) do
      type = b.fields["COV_TYPE"]
      rows = Enum.map(b.rows, fn row -> {elem(row, 0), Tuple.delete_at(row, 0)} end)

      {:ok,
       %{type: type, units: Fields.units(type), frame: b.fields["COV_REF_FRAME"], samples: rows}}
    end
  end

  defp select(blocks, i) do
    case is_integer(i) and i >= 0 and Enum.fetch(blocks, i) do
      {:ok, b} -> {:ok, b}
      _ -> {:error, :unknown_history}
    end
  end
end
