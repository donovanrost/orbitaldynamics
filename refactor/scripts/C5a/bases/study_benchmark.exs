for file <- ["study_results/study_benchmark.json", "study_results/nx_study_benchmark.json"],
    do: file |> File.read!() |> JSON.decode!()
