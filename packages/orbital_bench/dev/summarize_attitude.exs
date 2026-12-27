defmodule AttitudeSummary do
  def summarize(files) do
    data = Enum.map(files, &(File.read!(&1) |> :json.decode()))
    [_] = Enum.uniq_by(data, & &1["build"])

    for {workload, batches} <- Enum.group_by(data, & &1["workload"]), into: %{} do
      # One ordered digest vector across all fresh VMs, warm repeats and placements.
      vectors =
        for batch <- batches,
            run <- batch["runs"],
            do: Enum.map(run["rows"], &{&1["index"], &1["status"], &1["digest"]})

      [_] = Enum.uniq(vectors)

      modes =
        for {mode, group} <- Enum.group_by(batches, & &1["mode"]), into: %{} do
          vms =
            for batch <- group do
              [cold, a, b, c] = Enum.map(batch["runs"], &measure/1)
              peaks = reduce(Enum.map(batch["runs"], & &1["rss_bytes"]), &Enum.max/1)
              %{cold: cold, warm: reduce([a, b, c], &median/1), vm_peak: peaks}
            end

          {mode, reduce(vms, fn runs -> reduce(runs, &stats/1) end)}
        end

      {workload, modes}
    end
  end

  defp measure(run) do
    rows = run["rows"]
    stages = reduce(Enum.map(rows, & &1["timings_us"]), &Enum.sum/1)

    totals =
      reduce(
        Enum.map(
          rows,
          &Map.take(&1, ~w(input_bytes result_bytes residual_us encode_us verify_us))
        ),
        &Enum.sum/1
      )

    Map.take(run, ~w(wall_us aggregation_us p50_us p99_us per_second))
    |> Map.put("wire_bytes", Enum.sum(Map.values(run["wire_bytes"])))
    |> Map.merge(run["rss_bytes"])
    |> Map.merge(stages)
    |> Map.merge(totals)
  end

  defp reduce([first | _] = maps, fun) do
    for key <- Map.keys(first), into: %{}, do: {key, fun.(Enum.map(maps, &Map.fetch!(&1, key)))}
  end

  defp median(values) do
    sorted = Enum.sort(values)
    n = length(values)
    (Enum.at(sorted, div(n, 2)) + Enum.at(sorted, div(n - 1, 2))) / 2
  end

  defp stats(values) do
    n = length(values)
    mean = Enum.sum(values) / n

    cv =
      if n > 1 and mean > 0 do
        :math.sqrt(Enum.sum(for x <- values, do: (x - mean) ** 2) / (n - 1)) / mean
      else
        :null
      end

    %{median: median(values), min: Enum.min(values), max: Enum.max(values), cv: cv}
  end
end

System.argv() |> AttitudeSummary.summarize() |> :json.format() |> IO.puts()
