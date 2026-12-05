defmodule OrbitalWorkbench.StudyRunner do
  @moduledoc "Adapters from saved workbench inputs to library analyses and browser-sized results."
  alias OrbitalWorkbench.{Workbench, ResultProjection}
  alias OrbitalWorkbench.Missions.Commanding
  alias OrbitalWorkbench.Events.StationContacts

  alias Orbital.{
    MissionReference.ReferenceMission,
    MissionAnalysis.Attitude,
    MissionAnalysis.Scheduling
  }

  alias Orbital.MissionReference.Operations.Scenario

  def execute(run) do
    started = System.monotonic_time(:millisecond)
    directory = Workbench.run_directory(run.id)
    File.mkdir_p!(directory)
    write!(directory, "inputs.json", run.inputs)
    prepared = ReferenceMission.prepare!(run.inputs["mission"])
    tracks = ResultProjection.tracks(prepared)
    {inputs, delivery} = commanding(run, prepared, directory)
    result = analyze(run, directory, prepared, delivery)
    Workbench.update_run!(run, %{phase: "Detecting orbital events"})
    events = OrbitalWorkbench.Events.compute(prepared, inputs)

    result =
      Map.merge(result, %{
        "tracks" => tracks,
        "events" => events,
        "mission" => run.inputs["mission"],
        "library_version" => run.inputs["library_version"],
        "commanding" => delivery && Commanding.summary(run.inputs, delivery)
      })

    Workbench.update_run!(run, %{
      status: "completed",
      phase: "Results ready",
      result: result,
      elapsed_ms: System.monotonic_time(:millisecond) - started
    })
  rescue
    exception ->
      require Logger

      Logger.error(
        "Study #{run.id} failed: #{Exception.format(:error, exception, __STACKTRACE__)}"
      )

      Workbench.update_run!(run, %{
        status: "failed",
        phase: "Study failed",
        error: Exception.message(exception)
      })
  end

  # Services that need an uplink: find every pass first, since the planner holds each service
  # until a pass that could carry its command. The passes are reused for the event lanes.
  defp commanding(%{kind: "mission", inputs: inputs} = run, prepared, directory) do
    if Commanding.applies?(inputs["document"]) do
      Workbench.update_run!(run, %{phase: "Finding ground station passes for uplinks"})

      windows =
        case StationContacts.windows(prepared, inputs["stations"]) do
          {:ok, windows} ->
            windows

          {:error, reason} ->
            raise ArgumentError, "Station pass search failed: #{inspect(reason)}"
        end

      case Commanding.delivery(inputs, windows) do
        {:ok, delivery} ->
          write!(directory, "command_delivery.json", delivery)
          {Map.put(inputs, "computed_station_contacts", windows), delivery}

        {:error, message} ->
          raise ArgumentError, message
      end
    else
      {inputs, nil}
    end
  end

  defp commanding(run, _prepared, _directory), do: {run.inputs, nil}

  defp analyze(
         %{kind: "mission", inputs: %{"planning" => planning}} = run,
         directory,
         _prepared,
         delivery
       )
       when is_map(planning) do
    Workbench.update_run!(run, %{
      phase: "Planning slews and checking battery, wheels and temperature"
    })

    planning =
      if delivery,
        do: Map.put(planning, "scheduling", Commanding.scheduling(delivery)),
        else: planning

    report = plan!(run.inputs["mission"], planning) |> json_value()
    write!(directory, "report.json", report)
    %{"stages" => [ResultProjection.stage(report, "Detailed plan")], "operations" => nil}
  end

  defp analyze(%{kind: kind} = run, directory, prepared, delivery)
       when kind in ["illumination", "mission"] do
    Workbench.update_run!(run, %{
      phase: "Finding illumination opportunities and scheduling service"
    })

    options =
      if delivery,
        do:
          Keyword.put(
            prepared.options,
            :scheduling,
            Orbital.MissionReference.Scheduling.Reference.policy!(Commanding.scheduling(delivery))
          ),
        else: prepared.options

    {:ok, report} =
      Orbital.MissionAnalysis.run(
        prepared.assets,
        prepared.requests,
        prepared.context,
        options
      )

    report = Map.put(report, "reference_mission", prepared.metadata) |> json_value()
    write!(directory, "report.json", report)
    %{"stages" => [ResultProjection.stage(report, "Study result")], "operations" => nil}
  end

  defp analyze(%{kind: "operations"} = run, directory, _, _) do
    # Only compact projections are retained here; full snapshots are persisted as emitted.
    key = {:stages, run.id}
    Process.put(key, [])

    emit = fn name, value ->
      value = json_value(value)
      write!(directory, name, value)

      if name == "baseline_snapshot.json" or String.ends_with?(name, "revised_snapshot.json") do
        label =
          if name == "baseline_snapshot.json",
            do: "Initial plan",
            else: stage_label(name, run.inputs["scenario"])

        stage = ResultProjection.stage(value["payload"]["report"], label)
        Process.put(key, Process.get(key) ++ [stage])
        Workbench.update_run!(run, %{phase: label})
      end
    end

    operations =
      Scenario.run!(run.inputs["mission"], run.inputs["planning"], run.inputs["scenario"], emit)
      |> json_value()

    write!(directory, "report.json", operations)

    unless operations["verification_status"] == "passed" and
             operations["run_status"] == "completed",
           do: raise(ArgumentError, "Operations stopped for review; inspect the saved report")

    %{
      "stages" => Process.delete(key),
      "operations" =>
        Map.take(
          operations,
          ~w(verification_status run_status execution_summary final_accepted_execution_history limits)
        )
    }
  end

  # The planner re-checks the whole horizon for each candidate start, so budgets run out on
  # long, busy missions; say what to change rather than surfacing the library's reason code.
  defp plan!(mission, planning) do
    Orbital.MissionReference.Attitude.Reference.run!(mission, planning)
  rescue
    e in ArgumentError ->
      if Exception.message(e) =~ "budget_exhausted",
        do:
          reraise(
            ArgumentError,
            [
              message:
                "Detailed planning reached its evaluation limit before finishing. Shorten the horizon, " <>
                  "plan fewer requests at once, or switch the mission to geometric fidelity."
            ],
            __STACKTRACE__
          ),
        else: reraise(e, __STACKTRACE__)
  end

  defp stage_label(name, script) do
    [_, number] = Regex.run(~r/step-(\d+)/, name)

    script["steps"]
    |> Enum.at(String.to_integer(number) - 1)
    |> Map.fetch!("id")
    |> String.replace("_", " ")
    |> String.capitalize()
  end

  defp write!(directory, name, value),
    do: File.write!(Path.join(directory, name), Jason.encode!(value))

  # The library uses Erlang JSON's :null sentinel; Phoenix/Ecto use nil.
  defp json_value(value), do: value |> :json.encode() |> IO.iodata_to_binary() |> Jason.decode!()
end
