defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Executables do
  @moduledoc """
  Executable module allowlist, beam digests and candidate source-window bindings.
  """

  alias Orbital.Campaign.CandidateRefresh.CandidateActivityFields
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @executable_modules Spec.executable_modules()

  @doc false
  def candidate_source_window_binding(
        %{
          "id" => source_window_id,
          "type" => "ground_station_access",
          "scenario_id" => scenario_id,
          "ground_station_id" => ground_station_id,
          "assumptions" => %{} = assumptions
        } = window,
        index
      )
      when is_binary(source_window_id) and is_binary(scenario_id) and
             is_binary(ground_station_id) do
    timing_fields =
      CandidateActivityFields.event_timing_keys()
      |> Enum.map(&Atom.to_string/1)

    source_window =
      window
      |> Map.take(["id", "type", "max_elevation_deg", "minimum_elevation_deg"])
      |> Map.merge(Map.take(assumptions, timing_fields))

    {:ok,
     %{
       "candidate_activity_id" =>
         CandidateActivityFields.activity_id(
           scenario_id,
           "downlink",
           ground_station_id,
           index
         ),
       "source_window_id" => source_window_id,
       "source_window" => source_window
     }}
  end

  def candidate_source_window_binding(_window, index),
    do: {:error, {:invalid_access_window_binding, index}}

  @doc false
  def current_executable_beam_digests do
    executable_modules()
    |> Enum.reduce_while({:ok, %{}}, fn {name, module}, {:ok, acc} ->
      case executable_beam_digest(module) do
        {:ok, digest} -> {:cont, {:ok, Map.put(acc, name, digest)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  @doc false
  def executable_modules, do: @executable_modules

  for {_name, module} <- @executable_modules do
    defp executable_beam_digest(unquote(module)) do
      executable_beam_digest(unquote(module), fn ->
        encode_beam_md5(unquote(module), unquote(module).module_info(:md5))
      end)
    end
  end

  defp executable_beam_digest(module, digest_fun) do
    try do
      digest_fun.()
    rescue
      _error -> unavailable_executable_beam_digest(module)
    catch
      _kind, _reason -> unavailable_executable_beam_digest(module)
    end
  end

  defp encode_beam_md5(_module, digest) when is_binary(digest) and byte_size(digest) == 16,
    do: {:ok, Base.encode16(digest, case: :lower)}

  defp encode_beam_md5(module, _digest),
    do: unavailable_executable_beam_digest(module)

  defp unavailable_executable_beam_digest(module),
    do: {:error, {:execution_policy_drift, {:unavailable_executable_beam_digest, module}}}
end
