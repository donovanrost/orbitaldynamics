defmodule Mix.Tasks.Orbital.Mission.Attitude do
  use Mix.Task

  @shortdoc "Plan acquisition, sampled tracking and activity transitions with explicit attitude limits"
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.{MissionReference.Attitude.Reference, MissionAnalysis.Attitude.Report}
  @impl true
  def run(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [
          study: :string,
          discovery_workers: :integer,
          output_dir: :string,
          screen_pairs: :boolean,
          limb_intervals: :boolean,
          beam_intervals: :boolean,
          idle_battery_bounds: :boolean
        ]
      )

    unless rest == [] and invalid == [] and is_binary(opts[:output_dir]) and
             is_binary(opts[:study]),
           do:
             Mix.raise(
               "required: --study PATH --output-dir DIRECTORY [--discovery-workers N] [--screen-pairs] [--limb-intervals] [--beam-intervals] [--idle-battery-bounds]"
             )

    Mix.Task.run("app.start")
    study = ReferenceMission.load!(opts[:study])
    mission_path = Path.expand(study["mission_manifest"], Path.dirname(Path.expand(opts[:study])))
    mission = ReferenceMission.load!(mission_path)
    beam? = Keyword.get(opts, :beam_intervals, false)
    idle? = Keyword.get(opts, :idle_battery_bounds, false)
    limb? = idle? or beam? or Keyword.get(opts, :limb_intervals, false)
    screen = limb? or Keyword.get(opts, :screen_pairs, false)

    report =
      Reference.run!(mission, study,
        refined_screen: screen,
        discovery_workers: Keyword.get(opts, :discovery_workers, 1),
        limb_intervals: limb?,
        beam_intervals: beam?,
        idle_battery_bounds: idle?,
        include_samples: not screen
      )

    directory = Path.expand(opts[:output_dir])

    outputs = [
      {"report.json", [:json.encode(report), "\n"]},
      {"README.md", Report.markdown(report)}
    ]

    for {name, _} <- outputs do
      if Path.join(directory, name) in [Path.expand(opts[:study]), mission_path],
        do: Mix.raise("output must not overwrite input files")
    end

    File.mkdir_p!(directory)
    Enum.each(outputs, fn {name, bytes} -> File.write!(Path.join(directory, name), bytes) end)

    Mix.shell().info(
      "#{length(report["activities"])}/#{length(report["requests"])} requests scheduled with attitude evidence. #{Path.join(directory, "README.md")}"
    )
  end
end
