defmodule RefinedDiscoveryProfile do
  @moduledoc false
  alias Orbital.{Artifact.JsonSafety, Astro.SphericalScene, Events.EventSearch, MissionAnalysis}
  alias Orbital.MissionAnalysis.Opportunity
  alias Orbital.Reflector.Models.Illumination

  def start do
    # Capture outer search phases as well as inner validation/cache frames.
    old_depth = :erlang.system_flag(:backtrace_depth, 128)
    sampler = spawn_link(fn -> loop(MapSet.new(), %{}, System.monotonic_time(:millisecond)) end)
    session = :trace.session_create(:refined_discovery, sampler, [])
    Code.ensure_loaded!(MissionAnalysis)
    1 = :trace.function(session, {MissionAnalysis, :analyze_assets, 5}, true, [:local])
    1 = :trace.process(session, self(), true, [:call, :arity, :set_on_spawn])
    {session, sampler, old_depth}
  end

  def finish({session, sampler, old_depth}) do
    :trace.session_destroy(session)
    :erlang.system_flag(:backtrace_depth, old_depth)
    send(sampler, {:finish, self()})

    receive do
      {:discovery_profile, counts} -> counts
    end
  end

  defp loop(workers, counts, next) do
    receive do
      {:trace, pid, :call, {MissionAnalysis, :analyze_assets, 5}} ->
        loop(MapSet.put(workers, pid), counts, next)

      {:finish, caller} ->
        send(caller, {:discovery_profile, counts})
    after
      max(0, next - System.monotonic_time(:millisecond)) ->
        {live, counts} =
          Enum.reduce(workers, {MapSet.new(), counts}, fn pid, {live, acc} ->
            case Process.info(pid, [:status, :current_stacktrace]) do
              nil ->
                {live, acc}

              info ->
                stack = info[:current_stacktrace]

                acc =
                  if info[:status] in [:running, :runnable, :garbage_collecting] and
                       Enum.any?(stack, &match?({MissionAnalysis, :analyze_assets, 5, _}, &1)) do
                    phase = search_phase(stack)
                    cost = Enum.find_value(stack, "other", &cost/1)
                    Map.update(acc, {phase, cost}, 1, &(&1 + 1))
                  else
                    acc
                  end

                {MapSet.put(live, pid), acc}
            end
          end)

        loop(live, counts, System.monotonic_time(:millisecond) + 5)
    end
  end

  defp search_phase(stack) do
    # Scalar grid callbacks can be tail calls. refine/6 and the windows/6
    # reducer retain their frames while sampling; the other sample/4 caller
    # is the initial grid.
    Enum.find_value(stack, &phase/1) ||
      if Enum.any?(stack, &match?({EventSearch, :sample, 4, _}, &1)),
        do: "initial_scan",
        else: "other_discovery"
  end

  defp phase({Opportunity.Endpoints, _, _, _}), do: "endpoint"
  defp phase({EventSearch, :refine, _, _}), do: "root_refinement"
  defp phase({EventSearch, :audit, _, _}), do: "audit"

  defp phase({EventSearch, fun, _, _}) do
    name = Atom.to_string(fun)

    cond do
      fun == :grid_samples or String.starts_with?(name, "-grid_samples/") -> "initial_scan"
      fun == :windows or String.starts_with?(name, "-windows/") -> "window_midpoint"
      true -> nil
    end
  end

  defp phase(_), do: nil

  defp cost({m, _, _, _}) when m in [JsonSafety, MissionAnalysis.Evaluation],
    do: "evidence_validation"

  defp cost({m, _, _, _}) when m in [Illumination.Native.KernelV3, Illumination.Native.KernelV4],
    do: "native_dispatch"

  defp cost({SphericalScene, fun, _, _})
       when fun in [:environment_at, :fixed, :inertial, :orientation],
       do: "environment_and_rotation"

  defp cost({Illumination.Indexed, fun, _, _}) when fun in [:pack_state, :pack_site, :floats],
    do: "packing"

  defp cost({Illumination, :native_row, _, _}), do: "evidence_assembly"

  defp cost({Illumination.Native, _, _, _}), do: "native_wrapper_unattributed"
  defp cost({Illumination.Indexed, :dispatch, _, _}), do: "native_dispatch"
  defp cost({Illumination.Indexed, :decode, _, _}), do: "native_decode"

  defp cost({Illumination.Batch, _, _, _}), do: "batch_dispatch"

  defp cost({Illumination, fun, _, _}) when fun in [:finish_row, :full_row, :decode, :check],
    do: "evidence_assembly"

  defp cost({m, _, _, _}) when m in [SphericalScene, Illumination],
    do: "illumination_geometry_and_model"

  defp cost({m, fun, _, _}) when m in [Opportunity.Functions, Opportunity.Runner] do
    if fun in [:margin, :verify_margin!] or
         String.starts_with?(Atom.to_string(fun), ["-checked_function/", "-from_evaluation/"]),
       do: "margin_projection_and_checks",
       else: "opportunity_adapter"
  end

  defp cost({EventSearch.Function, _, _, _}), do: "event_function"
  defp cost({EventSearch.Context, _, _, _}), do: "event_cache_and_accounting"
  defp cost({EventSearch, _, _, _}), do: "event_search"
  defp cost(_), do: nil
end
