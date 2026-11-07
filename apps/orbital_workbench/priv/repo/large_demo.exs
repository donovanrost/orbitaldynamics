Logger.configure(level: :warning)

alias OrbitalWorkbench.Workbench
{:ok, study} = Workbench.ensure_large_example!()
{:ok, run} = Workbench.start_run(study.id)
IO.puts("Large fleet demo queued: http://localhost:4100/runs/#{run.id}")

Stream.repeatedly(fn -> Workbench.get_run_summary!(run.id) end)
|> Enum.reduce_while(nil, fn current, _ ->
  if current.status in ["completed", "failed"] do
    IO.puts("#{current.status}: #{current.phase} #{current.error}")
    {:halt, current}
  else
    receive do
    after
      500 -> :ok
    end

    {:cont, nil}
  end
end)
