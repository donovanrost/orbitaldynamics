defmodule Orbital.Estimation.EpochColumnsTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.Evidence.Columns
  alias Orbital.Foundation.Epoch

  test "residual and history epochs stay distinct across a one-femtosecond borrow" do
    anchor = Epoch.new!(820_540_800, :tai)
    epochs = [Epoch.add(anchor, 0, -1), anchor]

    for encoding <- [:json, :base64] do
      nodes =
        for epoch <- epochs,
            do: %{
              epoch: epoch,
              kind: :output,
              filtered: List.duplicate(0.0, 6),
              covariance_factor: List.duplicate(0.0, 21)
            }

      records =
        for {epoch, index} <- Enum.with_index(epochs) do
          %{
            epoch: epoch,
            index: index,
            id: index,
            type: :range,
            frame: "gcrf",
            units: ["km"],
            station_id: "s",
            track_id: nil,
            status: :accepted,
            reason: nil,
            raw: [0.0],
            whitened: [0.0]
          }
        end

      history = Columns.history(nodes, encoding)
      residuals = Columns.residuals(records, [[0.0], [0.0]], "batch", encoding)
      assert :ok = Columns.validate(history)
      assert :ok = Columns.validate(residuals)

      for columns <- [history, residuals["columns"]] do
        assert {:ok, [820_540_799, 820_540_800]} = Columns.unpack(columns["epoch_seconds"])
        assert {:ok, [999_999_999_999_999, 0]} = Columns.unpack(columns["epoch_femtoseconds"])
      end
    end
  end
end
