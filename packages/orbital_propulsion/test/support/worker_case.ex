defmodule Orbital.Propulsion.WorkerCase do
  @moduledoc false
  alias Orbital.Propulsion

  def run({design, catalog, conditions}) do
    with {:ok, compiled} <- Propulsion.compile(design, catalog),
         {:ok, instance} <- Propulsion.instantiate(compiled, conditions) do
      {:ok, compiled, instance}
    end
  end

  # Acknowledge completion while keeping the unpublished result on this VM.
  def stage(job) do
    result = run(job)
    {:ok, pid} = Agent.start(fn -> result end)
    {:ready, pid}
  end
end
