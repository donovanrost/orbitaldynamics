defmodule Orbital.Studies.CatalogLockTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.DatasetLock

  test "catalog selection participates in a study lock" do
    {:ok, snapshot} = Orbital.OrbitData.Catalog.bundled()
    lock = [snapshot.lock | DatasetLock.baseline()]
    assert :ok = DatasetLock.verify(lock, lock)

    changed =
      put_in(snapshot.lock, ["selection", "declarations_sha256"], String.duplicate("f", 64))

    assert {:error, {:dataset_selection_mismatch, "space_object_catalog", _, _, _}} =
             DatasetLock.verify(lock, [changed | DatasetLock.baseline()])
  end
end
