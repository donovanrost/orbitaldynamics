alias Orbital.Studies.Checkpoint.Implementation

[{host, reference}, {linux, actual}] =
  for path <- System.argv() do
    %{"mode" => "local", "workload" => "W3", "build" => build, "runs" => runs} =
      path |> File.read!() |> :json.decode()

    vectors =
      for run <- runs do
        %{"status" => "complete", "rows" => rows} = run
        true = Enum.map(rows, & &1["index"]) == Enum.to_list(0..1023)
        Enum.map(rows, fn %{"status" => "ok", "digest" => digest} -> digest end)
      end

    [vector] = Enum.uniq(vectors)
    {build, vector}
  end

true = host["revision"] == linux["revision"]
IO.inspect(Implementation.difference(host, linux), label: "First handshake difference")

left = host["implementation"]["native"]
right = linux["implementation"]["native"]
libraries = Enum.uniq(Map.keys(left) ++ Map.keys(right)) |> Enum.sort()

for name <- libraries, left[name] != right[name] do
  IO.inspect({name, left[name], right[name]}, label: "Native difference")
end

fixtures =
  for index <- 0..15 do
    path = "../orbital_attitude/test/fixtures/dynamics_baseline/acquisition_#{index}.json"
    :json.decode(File.read!(path))["output"]["sha256"]
  end

for {source, expected} <- [{"host", reference}, {"fixtures", fixtures}] do
  differences = for {{a, b}, i} <- Enum.with_index(Enum.zip(expected, actual)), a != b, do: i
  n = length(expected)
  IO.puts("Linux vs #{source} matched #{n - length(differences)}/#{n} fingerprints")
  IO.inspect(differences, label: "Differing indexes", limit: :infinity, charlists: :as_lists)
end
