defmodule Mix.Tasks.Orbital.Mission.Attitude do
  use Mix.Task

  @shortdoc "Plan acquisition, sampled tracking and activity transitions with explicit attitude limits"
  alias Orbital.MissionAnalysis.Admission
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.{MissionReference.Attitude.Reference, MissionAnalysis.Attitude.Report}
  @impl true
  def run(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [
          study: :string,
          admission: :string,
          data_budget: :boolean,
          discovery_workers: :integer,
          output_dir: :string,
          screen_pairs: :boolean,
          stream_evidence: :boolean,
          limb_intervals: :boolean,
          beam_intervals: :boolean,
          idle_horizon_bounds: :boolean,
          idle_battery_bounds: :boolean
        ]
      )

    unless rest == [] and invalid == [] and is_binary(opts[:output_dir]) and
             is_binary(opts[:study]),
           do:
             Mix.raise(
               "required: --study PATH --output-dir DIRECTORY [--admission BUDGET.json | --discovery-workers N] [--screen-pairs] [--stream-evidence] [--limb-intervals] [--beam-intervals] [--idle-battery-bounds] [--no-idle-horizon-bounds]"
             )

    Mix.Task.run("app.start")
    study = ReferenceMission.load!(opts[:study])
    mission_path = Path.expand(study["mission_manifest"], Path.dirname(Path.expand(opts[:study])))
    mission = ReferenceMission.load!(mission_path)
    beam? = Keyword.get(opts, :beam_intervals, false)
    idle? = Keyword.get(opts, :idle_battery_bounds, false)

    limb? =
      idle? or beam? or Keyword.get(opts, :limb_intervals, false) or
        Keyword.get(opts, :idle_horizon_bounds, false)

    stream? = Keyword.get(opts, :stream_evidence, false)
    screen = stream? or limb? or Keyword.get(opts, :screen_pairs, false)

    budget_path = opts[:admission] && Path.expand(opts[:admission])

    concurrency =
      if budget_path do
        if not stream? or opts[:discovery_workers],
          do: Mix.raise("--admission requires --stream-evidence and supplies the worker count")

        [admission: budget_path |> ReferenceMission.load!() |> Admission.from_map!()]
      else
        [discovery_workers: Keyword.get(opts, :discovery_workers, 1)]
      end

    directory = Path.expand(opts[:output_dir])

    for name <-
          ["report.json", "README.md"] ++
            if(opts[:data_budget], do: ["data_budget.json", "data_budget.md"], else: []) do
      if Path.join(directory, name) in [Path.expand(opts[:study]), mission_path, budget_path],
        do: Mix.raise("output must not overwrite input files")
    end

    File.mkdir_p!(directory)

    options =
      [
        refined_screen: screen,
        limb_intervals: limb?,
        interval_checks: if(beam?, do: ["reflected_beam"], else: []),
        idle_horizon_bounds: Keyword.get(opts, :idle_horizon_bounds, limb?),
        idle_battery_bounds: idle?,
        include_samples: not screen
      ] ++ concurrency

    report =
      if stream?,
        do: stream_plan(directory, mission, study, options),
        else: Reference.run!(mission, study, options)

    if opts[:data_budget] do
      evidence =
        if stream? do
          directory
          |> Path.join(report["evidence_file"])
          |> File.stream!(:line)
          |> Stream.map(&:json.decode/1)
        end

      budget =
        Orbital.MissionReference.Resource.DataBudget.build(
          study,
          if(evidence, do: Map.put(report, "verification_partitions", evidence), else: report)
        )

      publish(directory, "data_budget.json", [:json.encode(budget), "\n"])
      publish(directory, "data_budget.md", Orbital.DataStorage.markdown(budget))
    end

    publish(directory, "README.md", Report.markdown(report))
    publish(directory, "report.json", [:json.encode(report), "\n"])

    Mix.shell().info(
      "#{length(report["activities"])}/#{length(report["requests"])} requests scheduled with attitude evidence. #{Path.join(directory, "README.md")}"
    )
  end

  defp stream_plan(directory, mission, study, options) do
    name = "evidence-" <> Base.url_encode64(:crypto.strong_rand_bytes(12)) <> ".jsonl"
    file = Path.join(directory, name)
    partial = file <> ".partial"

    report_name = String.replace_prefix(name, "evidence-", "opportunities-") <> ".gz"
    report_file = Path.join(directory, report_name)
    report_partial = report_file <> ".partial"

    try do
      {report, _timings} =
        File.open!(report_partial, [:write, :binary, :exclusive, :delayed_write], fn report_io ->
          File.open!(partial, [:write, :binary, :exclusive], fn evidence_io ->
            write = fn batch -> IO.binwrite(evidence_io, [:json.encode(batch), "\n"]) end
            discover = fn batch -> write.(Map.put(batch, "section", "discovery")) end

            Reference.run_profiled!(
              mission,
              study,
              options ++
                [
                  discovery_sink: discover,
                  verification_sink: write,
                  report_sink: {:gzip, fn frame -> IO.binwrite(report_io, frame) end}
                ]
            )
          end)
        end)

      File.rename!(partial, file)
      File.rename!(report_partial, report_file)

      report
      |> Map.put("evidence_file", name)
      |> put_in(["report_stream", "file"], report_name)
    after
      File.rm(partial)
      File.rm(report_partial)
    end
  end

  defp publish(directory, name, contents) do
    destination = Path.join(directory, name)
    temp = destination <> "." <> Base.url_encode64(:crypto.strong_rand_bytes(12))

    try do
      File.write!(temp, contents, [:exclusive])
      File.rename!(temp, destination)
    after
      File.rm(temp)
    end
  end
end
