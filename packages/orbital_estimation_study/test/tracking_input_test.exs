defmodule Orbital.EstimationStudy.TrackingInputTest do
  use ExUnit.Case, async: true
  alias Orbital.EstimationStudy.{TrackingInput, TrackingInputSpec}

  @fixtures Path.expand("../../orbital_fixtures", __DIR__)
  defp read(path), do: Path.join(@fixtures, path) |> File.read!() |> JSON.decode!()

  test "published tracking schema matches its owner" do
    expected = read("schemas/tracking_input.v1.schema.json")
    actual = Orbital.Artifact.Spec.Publication.document(TrackingInputSpec.__spec__(), %{}, %{})

    assert JSON.decode!(JSON.encode!(actual)) ==
             Map.drop(expected, ["$id", "$schema", "title", "x-orbital-dynamics"])
  end

  test "embedded observations bind their digest and reject inconsistent declarations" do
    doc = read("study_results/tracking_embedded.json")
    bytes = doc["tdm"]["content"]
    load = fn input -> TrackingInput.load(input, %{range: 1.0}) end
    assert {:ok, [ms], %{"sha256" => hash}} = load.(doc)
    assert hash == Orbital.Artifact.Encoding.sha256_hex(bytes)
    assert ms.track_id == hash <> "/0"

    assert {:error, %{pointer: "/two_way_scaling", reason: :unused}} =
             load.(Map.put(doc, "two_way_scaling", "half"))

    assert {:error, %{pointer: "/tdm"}} =
             load.(put_in(doc, ["tdm", "odd.key[1]~/"], 1))

    assert {:error, %{pointer: "/tdm/sha256"}} =
             load.(put_in(doc, ["tdm", "sha256"], String.duplicate("0", 64)))

    assert {:error, %{pointer: "/stations/1/participant"}} =
             load.(
               update_in(doc, ["stations"], fn [s] ->
                 [s, %{s | "participant" => " site ", "station_id" => "site2"}]
               end)
             )

    [_, segment] = :binary.split(bytes, "META_START")
    mixed = bytes <> "META_START" <> String.replace(segment, "UTC", "TAI")

    assert {:error, %{pointer: "/time_system", segment: 1}} =
             load.(put_in(doc, ["tdm", "content"], mixed))

    bad = String.replace(bytes, "RANGE =", "DOPPLER_COUNT =")
    assert {:error, %{pointer: "/tdm", segment: 0}} = load.(put_in(doc, ["tdm", "content"], bad))
  end
end
