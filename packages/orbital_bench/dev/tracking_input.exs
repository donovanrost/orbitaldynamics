# From orbital_estimation_study: mix run ../orbital_bench/dev/tracking_input.exs
alias Orbital.Ccsds.Tdm
alias Orbital.EstimationStudy.TrackingInput
alias Orbital.Foundation.SurfaceSite

doc = File.read!("../orbital_fixtures/study_results/tracking_embedded.json") |> JSON.decode!()
n = 10_000
[header, data] = String.split(doc["tdm"]["content"], "DATA_START\n")
[line, _] = String.split(data, "DATA_STOP")

bytes =
  header <>
    "DATA_START\n" <>
    for(
      i <- 1..n,
      into: "",
      do:
        String.replace(
          line,
          "12:01:00",
          "12:01:00." <> String.pad_leading(Integer.to_string(i), 6, "0")
        )
    ) <> "DATA_STOP\n"

input = put_in(doc, ["tdm", "content"], bytes)
{:ok, %{segments: [seg]}} = Tdm.decode(bytes)
sites = %{"SITE" => SurfaceSite.new!("site", 0, 0)}
noise = %{range: 1.0}

for {label, fun} <- [
      decode: fn -> {:ok, _} = Tdm.decode(bytes) end,
      digest: fn -> :crypto.hash(:sha256, bytes) end,
      # Amortize the path, participant and weather setup over the same segment.
      segment_setup: fn ->
        {:ok, []} =
          Orbital.Estimation.Tdm.measurements(%{seg | observations: []}, sites,
            spacecraft: input["spacecraft"],
            noise: noise
          )
      end,
      measurements: fn ->
        {:ok, ms} =
          Orbital.Estimation.Tdm.measurements(seg, sites,
            spacecraft: input["spacecraft"],
            noise: noise
          )

        ^n = length(ms)
      end,
      intake: fn ->
        {:ok, ms, _} = TrackingInput.load(input, noise)
        ^n = length(ms)
      end
    ] do
  fun.()
  samples = for _ <- 1..5, do: elem(:timer.tc(fun), 0)

  IO.inspect({label, n, Enum.at(Enum.sort(samples), 2) / n},
    label: "median microseconds per observation"
  )
end
