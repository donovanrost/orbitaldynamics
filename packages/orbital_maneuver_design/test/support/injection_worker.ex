defmodule Orbital.ManeuverDesign.InjectionWorker do
  @moduledoc false
  alias Orbital.ManeuverDesign, as: MD
  alias MD.Problem

  def identity do
    native =
      :orbital_maneuver_design |> :code.priv_dir() |> Path.join("targeting.so") |> File.read!()

    {MD.module_info(:md5), Problem.module_info(:md5), MD.Native.module_info(:md5),
     :crypto.hash(:sha256, native)}
  end

  def run({p, opts} = input, hold) do
    {result, attempts, successes} = observed(p, opts)

    output =
      case result do
        {:ok, s} -> {:ok, Map.delete(s, :metrics), s.metrics.evaluations, JSON.encode!(s.plan)}
        error -> error
      end

    if hold do
      Process.register(self(), :targeting_ready)

      receive do
        :deliver -> :ok
      after
        10_000 -> raise "delivery timed out"
      end
    end

    {Orbital.Artifact.CanonicalTerm.digest!(input), output, attempts, successes}
  end

  # Count failed propagations without changing the solver or its public metrics.
  defp observed(p, opts) do
    Code.ensure_loaded!(Problem)
    session = :trace.session_create(:targeting, self(), [])

    try do
      1 =
        :trace.function(session, {Problem, :evaluate, 2}, [{:_, [], [{:return_trace}]}], [:local])

      task =
        Task.async(fn ->
          receive do
            :go -> MD.solve(p, opts)
          end
        end)

      1 = :trace.process(session, task.pid, true, [:call])
      send(task.pid, :go)
      result = Task.await(task, 10_000)
      collect(:trace.delivered(session, :all), result, [], 0)
    after
      :trace.session_destroy(session)
    end
  end

  defp collect(ref, result, xs, n) do
    receive do
      {:trace, _, :call, {Problem, :evaluate, [_, x]}} ->
        collect(ref, result, [x | xs], n)

      {:trace, _, :return_from, {Problem, :evaluate, 2}, {:ok, _}} ->
        collect(ref, result, xs, n + 1)

      {:trace, _, :return_from, {Problem, :evaluate, 2}, {:error, _}} ->
        collect(ref, result, xs, n)

      {:trace_delivered, :all, ^ref} ->
        {result, Enum.reverse(xs), n}
    after
      5000 -> raise "missing trace barrier"
    end
  end
end
