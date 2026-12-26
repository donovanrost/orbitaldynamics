defmodule Orbital.EstimationStudy.TrackingInputTest do
  use ExUnit.Case, async: true
  alias Orbital.EstimationStudy.{TrackingInput, TrackingInputSpec}

  @fixtures Path.expand("../../orbital_fixtures", __DIR__)
  defp read(path), do: Path.join(@fixtures, path) |> File.read!() |> JSON.decode!()

  test "three-way frequency import pins the ICD ratio and both leg calibrations" do
    doc = read("study_results/tracking_embedded.json")
    [site] = doc["stations"]

    bytes =
      doc["tdm"]["content"]
      |> String.replace("MODE =", "PARTICIPANT_3 = RX\nMODE =")
      |> String.replace(
        "PATH = 2,1",
        "PATH = 1,2,3\nINTEGRATION_INTERVAL = 10\nINTEGRATION_REF = END"
      )
      |> String.replace(
        "RANGE = 2000-01-01T12:01:00 640.0",
        "TRANSMIT_FREQ_1 = 2000-01-01T12:00:00 7200000000\nRECEIVE_FREQ_3 = 2000-01-01T12:01:00 8400000000"
      )

    ratio = %{"numerator" => 880, "denominator" => 749}

    legs = [
      %{"leg" => "uplink", "stec_tecu" => 20},
      %{"leg" => "downlink", "vtec_tecu" => 30, "height_km" => 450, "radius_km" => 6371}
    ]

    input =
      Map.merge(doc, %{
        "tdm" => %{"content" => bytes},
        "stations" => [site, %{site | "participant" => "RX", "station_id" => "rx"}],
        "turnaround" => ratio,
        "ionosphere" => legs
      })

    assert {:ok, [m], %{"turnaround" => ^ratio, "ionosphere" => ^legs}} =
             TrackingInput.load(input, %{integrated_frequency: 0.1})

    assert m.path == :three_way and m.site.id == "rx" and m.transmitter.id == "site"
    assert m.ionosphere.downlink == {:vtec, 30, {:single_layer, 450, 6371}}

    assert {:error, %{pointer: "/ionosphere"}} =
             TrackingInput.load(%{input | "ionosphere" => [hd(legs), hd(legs)]}, %{})
  end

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
