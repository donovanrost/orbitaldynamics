defmodule Mix.Tasks.OrbitalDynamics.Mission.Run do
  use Mix.Task
  @shortdoc "Run an analysis-only configurable reference mission"
  @moduledoc """
  Run `mix orbital_dynamics.mission.run --manifest PATH --output PATH`.
  Use `--compact --discovery-workers 4` for concurrent sampled discovery with compact evidence.
  Add `--screen-pairs` for compact output with conservative sampled visibility screening.
  The standalone mission_analysis.v1 report is not an executable campaign plan.
  """
  @impl true
  def run(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [
          manifest: :string,
          output: :string,
          compact: :boolean,
          screen_pairs: :boolean,
          discovery_workers: :integer
        ]
      )

    unless rest == [] and invalid == [] and is_binary(opts[:manifest]) and
             is_binary(opts[:output]),
           do:
             Mix.raise(
               "required: --manifest PATH --output PATH [--compact] [--screen-pairs] [--discovery-workers N]"
             )

    path = Path.expand(opts[:output])
    if path == Path.expand(opts[:manifest]), do: Mix.raise("output must differ from manifest")
    Mix.Task.run("app.start")
    config = OrbitalDynamics.MissionAnalysis.ReferenceMission.load!(opts[:manifest])

    report =
      OrbitalDynamics.MissionAnalysis.ReferenceMission.run!(config,
        include_samples: !(opts[:compact] || opts[:screen_pairs]),
        screen_pairs: Keyword.get(opts, :screen_pairs, false),
        discovery_workers: Keyword.get(opts, :discovery_workers, 1)
      )

    File.mkdir_p!(Path.dirname(path))
    write_report!(path, report)

    Mix.shell().info(
      "#{length(report["activities"])}/#{length(report["requests"])} requests scheduled; #{length(report["opportunities"])} sampled opportunities. Analysis: #{path}"
    )
  end

  # Bound temporary encoder memory to one row of each top-level report array.
  defp write_report!(path, report) do
    fields =
      report
      |> Stream.with_index()
      |> Stream.flat_map(fn {{key, value}, i} ->
        header = [separator(i), :json.encode(key), ":"]
        Stream.concat([header], encode_value(value))
      end)

    tmp = path <> "." <> Base.url_encode64(:crypto.strong_rand_bytes(12)) <> ".tmp"

    try do
      Stream.concat([["{"], fields, ["}\n"]])
      |> Enum.into(File.stream!(tmp, [:delayed_write, :exclusive]))

      File.rename!(tmp, path)
    after
      File.rm(tmp)
    end
  end

  defp encode_value(value) when is_list(value) do
    rows =
      value
      |> Stream.with_index()
      |> Stream.map(fn {row, i} -> [separator(i), :json.encode(row)] end)

    Stream.concat([["["], rows, ["]"]])
  end

  defp encode_value(value), do: [:json.encode(value)]
  defp separator(0), do: ""
  defp separator(_), do: ","
end
