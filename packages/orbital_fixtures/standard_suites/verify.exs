defmodule Orbital.Fixtures.Verify do
  @moduledoc false
  # Some parser tests need the original paths. Admit their inputs once before
  # the suite starts, using the same descriptor pins as validation replay.
  def collections!(ids) do
    index = JSON.decode!(File.read!(Path.join(__DIR__, "index.json")))
    root = Path.expand("../..", __DIR__)

    Enum.each(ids, fn id ->
      row = Map.fetch!(index, id)
      pin = %{dataset: row["dataset"], sha256: row["sha256"]}
      Orbital.Artifact.Dataset.Bundle.load!(Path.join(root, row["path"]), pin)
    end)
  end
end
