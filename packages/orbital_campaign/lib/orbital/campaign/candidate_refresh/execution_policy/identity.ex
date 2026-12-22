defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Identity do
  @moduledoc """
  Refresh identity and execution-identity alias validation for execution policies.
  """

  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Inputs
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @coverage_keys Spec.coverage_keys()
  @execution_module_aliases Spec.execution_module_aliases()
  @serialized_execution_identity_surfaces Spec.serialized_execution_identity_surfaces()
  @structured_provider_aliases Spec.structured_provider_aliases()

  @doc false
  def validate_refresh_execution_identity_surfaces(value, path \\ "$")

  def validate_refresh_execution_identity_surfaces(nil, _path), do: :ok
  def validate_refresh_execution_identity_surfaces(:null, _path), do: :ok

  def validate_refresh_execution_identity_surfaces(%{} = map, path) do
    with :ok <- validate_execution_identity_aliases(map, path) do
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce_while(:ok, fn {field, value}, :ok ->
        case validate_refresh_execution_identity_surfaces(value, path <> "." <> field) do
          :ok -> {:cont, :ok}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  def validate_refresh_execution_identity_surfaces(values, path) when is_list(values) do
    values
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {value, index}, :ok ->
      case validate_refresh_execution_identity_surfaces(value, "#{path}[#{index}]") do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  def validate_refresh_execution_identity_surfaces(_value, _path), do: :ok

  @doc false
  def validate_refresh_identity_aliases(%{} = refresh, %{} = initial_state, %{} = coverage) do
    accepted_state = Map.get(refresh, "accepted_planning_state")
    mission_state = Map.get(refresh, "mission_state", %{})

    state =
      case accepted_state do
        %{"spacecraft_states" => [%{} = value]} -> value
        _value -> nil
      end

    with true <- is_map(accepted_state),
         true <- is_map(state),
         true <- is_map(mission_state),
         :ok <-
           Inputs.validate_projection(
             :snapshot_id,
             [
               accepted_state["snapshot_id"],
               state["snapshot_id"],
               get_in(state, ["metadata", "snapshot_id"]),
               get_in(state, ["metadata", "scenario_snapshot_id"]),
               get_in(state, ["source", "snapshot_id"]),
               refresh["snapshot_id"],
               refresh["scenario_snapshot_id"],
               mission_state["snapshot_id"],
               mission_state["scenario_snapshot_id"]
             ],
             initial_state["snapshot_id"],
             &identity_string/1
           ),
         :ok <-
           Inputs.validate_projection(
             :spacecraft_id,
             [
               state["spacecraft_id"],
               get_in(state, ["metadata", "spacecraft_id"]),
               accepted_state["spacecraft_id"],
               refresh["spacecraft_id"],
               mission_state["spacecraft_id"]
             ],
             initial_state["spacecraft_id"],
             &identity_string/1
           ),
         :ok <-
           Inputs.validate_projection(
             :scenario_id,
             [
               state["scenario_id"],
               get_in(state, ["metadata", "scenario_id"]),
               accepted_state["scenario_id"],
               refresh["scenario_id"],
               mission_state["scenario_id"]
             ],
             initial_state["scenario_id"],
             &identity_string/1
           ),
         :ok <-
           Inputs.validate_projection(
             :body,
             [
               state["body"],
               get_in(state, ["metadata", "body"]),
               get_in(state, ["metadata", "center_name"]),
               accepted_state["body"],
               get_in(accepted_state, ["source", "body"]),
               get_in(accepted_state, ["source", "center_name"]),
               refresh["body"],
               refresh["center_name"],
               mission_state["body"],
               mission_state["center_name"]
             ],
             initial_state["body"],
             &identity_token/1
           ),
         :ok <-
           Inputs.validate_projection(
             :frame,
             [
               state["frame"],
               get_in(state, ["metadata", "frame"]),
               accepted_state["frame"],
               refresh["frame"],
               mission_state["frame"]
             ],
             initial_state["frame"],
             &identity_token/1
           ),
         :ok <-
           Inputs.validate_projection(
             :time_scale,
             [
               get_in(state, ["epoch", "scale"]),
               get_in(state, ["metadata", "time_scale"]),
               get_in(accepted_state, ["current_epoch", "scale"]),
               get_in(refresh, ["current_epoch", "scale"]),
               get_in(mission_state, ["current_epoch", "scale"]),
               accepted_state["time_scale"],
               refresh["time_scale"],
               mission_state["time_scale"]
             ],
             initial_state["time_scale"],
             &identity_token/1
           ),
         :ok <-
           Inputs.validate_projection(
             :current_epoch_s,
             [
               Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(
                 get_in(state, ["epoch"])
               ),
               accepted_state["current_epoch_s"],
               Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(
                 get_in(accepted_state, ["current_epoch"])
               ),
               refresh["current_epoch_s"],
               Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(
                 get_in(refresh, ["current_epoch"])
               ),
               mission_state["current_epoch_s"],
               Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(
                 get_in(mission_state, ["current_epoch"])
               ),
               coverage["starts_at_s"]
             ],
             initial_state["epoch_s"],
             &identity_number/1
           ),
         :ok <- validate_horizon_projections(refresh, accepted_state, mission_state, coverage) do
      :ok
    else
      false -> {:error, {:invalid_policy_input, :refresh_identity_input}}
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_refresh_identity_aliases(_refresh, _initial_state, _coverage),
    do: {:error, {:invalid_policy_input, :refresh_identity_input}}

  @doc false
  def validate_refresh_identity_input(request) do
    refresh = request.refresh_identity_input
    accepted_state = Map.get(refresh, "accepted_planning_state")
    horizon = Map.get(refresh, "remaining_horizon")

    state =
      case accepted_state do
        %{"spacecraft_states" => [%{} = state]} -> state
        _value -> nil
      end

    with true <- is_map(accepted_state),
         true <- is_map(state),
         true <- is_map(horizon),
         :ok <-
           Inputs.require_equal(
             accepted_state["snapshot_id"],
             request.initial_state["snapshot_id"],
             {:policy_refresh_identity_mismatch, :snapshot_id}
           ),
         :ok <-
           Inputs.require_equal(
             state["spacecraft_id"],
             request.initial_state["spacecraft_id"],
             {:policy_refresh_identity_mismatch, :spacecraft_id}
           ),
         :ok <-
           Inputs.require_equal(
             state["scenario_id"],
             request.initial_state["scenario_id"],
             {:policy_refresh_identity_mismatch, :scenario_id}
           ),
         :ok <-
           Inputs.require_equal(
             Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(get_in(state, ["epoch"])),
             request.initial_state["epoch_s"],
             {:policy_refresh_identity_mismatch, :state_epoch_s}
           ),
         :ok <-
           Inputs.require_equal(
             get_in(state, ["epoch", "scale"]),
             request.initial_state["time_scale"],
             {:policy_refresh_identity_mismatch, :time_scale}
           ),
         :ok <-
           Inputs.require_equal(
             state["frame"],
             request.initial_state["frame"],
             {:policy_refresh_identity_mismatch, :frame}
           ),
         :ok <-
           Inputs.require_equal(
             get_in(state, ["state_vector", "position_km"]),
             request.initial_state["position_km"],
             {:policy_refresh_identity_mismatch, :position_km}
           ),
         :ok <-
           Inputs.require_equal(
             get_in(state, ["state_vector", "velocity_km_s"]),
             request.initial_state["velocity_km_s"],
             {:policy_refresh_identity_mismatch, :velocity_km_s}
           ),
         :ok <-
           Inputs.require_equal(
             refresh["current_epoch_s"],
             request.initial_state["epoch_s"],
             {:policy_refresh_identity_mismatch, :current_epoch_s}
           ),
         :ok <-
           Inputs.require_equal(
             Map.take(horizon, @coverage_keys),
             request.coverage,
             {:policy_refresh_identity_mismatch, :remaining_horizon}
           ),
         :ok <-
           validate_refresh_identity_aliases(
             refresh,
             request.initial_state,
             request.coverage
           ) do
      :ok
    else
      false -> {:error, {:invalid_policy_input, :refresh_identity_input}}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def validate_execution_identity_aliases(map, path) do
    aliases =
      if String.ends_with?(path, ".capability"),
        do: [],
        else:
          @execution_module_aliases ++
            [
              {"evaluation_api",
               cond do
                 String.ends_with?(path, ".access") -> "access/2"
                 String.ends_with?(path, ".eclipse") -> "eclipse/2"
                 true -> "fetch_captured/3"
               end}
            ]

    Enum.reduce_while(aliases, :ok, fn {field, expected}, :ok ->
      case Map.fetch(map, field) do
        :error ->
          {:cont, :ok}

        {:ok, value} when field in @structured_provider_aliases and is_map(value) ->
          {:cont, :ok}

        {:ok, value} ->
          if execution_identity_matches?(value, expected),
            do: {:cont, :ok},
            else: {:halt, execution_identity_conflict(path <> "." <> field, expected, value)}
      end
    end)
  end

  @doc false
  def validate_serialized_execution_identity_surfaces(map) do
    if Inputs.serialized_policy_request?(map) do
      Enum.reduce_while(@serialized_execution_identity_surfaces, :ok, fn {fields, expected},
                                                                         :ok ->
        path = "$." <> Enum.join(fields, ".")

        case fetch_path(map, fields) do
          {:ok, ^expected} -> {:cont, :ok}
          {:ok, actual} -> {:halt, execution_identity_conflict(path, expected, actual)}
          :error -> {:halt, execution_identity_conflict(path, expected, :missing)}
        end
      end)
    else
      :ok
    end
  end

  defp execution_identity_matches?(value, expected) when is_binary(value),
    do: value == expected

  defp execution_identity_matches?(_value, _expected), do: false

  defp execution_identity_conflict(path, expected, actual),
    do: {:error, {:conflicting_execution_identity, path, expected, actual}}

  defp fetch_path(map, fields) do
    Enum.reduce_while(fields, {:ok, map}, fn field, {:ok, value} ->
      case value do
        %{} ->
          case Map.fetch(value, field) do
            {:ok, child} -> {:cont, {:ok, child}}
            :error -> {:halt, :error}
          end

        _value ->
          {:halt, :error}
      end
    end)
  end

  defp validate_horizon_projections(refresh, accepted_state, mission_state, coverage) do
    [
      refresh["remaining_horizon"],
      accepted_state["remaining_horizon"],
      mission_state["remaining_horizon"]
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.reduce_while(:ok, fn projection, :ok ->
      case normalize_horizon_identity(projection) do
        {:ok, ^coverage} -> {:cont, :ok}
        {:ok, _other} -> {:halt, {:error, {:conflicting_identity_projection, :remaining_horizon}}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp normalize_horizon_identity(%{} = horizon) do
    starts_at_s = Map.get(horizon, "starts_at_s")
    ends_at_s = Map.get(horizon, "ends_at_s")
    output_step_s = Map.get(horizon, "output_step_s")
    stated_duration_s = Map.get(horizon, "duration_s")

    with starts_at_s when not is_nil(starts_at_s) <- identity_number(starts_at_s),
         ends_at_s when not is_nil(ends_at_s) <- identity_number(ends_at_s),
         output_step_s when not is_nil(output_step_s) <- identity_number(output_step_s),
         duration_s when not is_nil(duration_s) <-
           identity_number(
             if(is_nil(stated_duration_s),
               do: ends_at_s - starts_at_s,
               else: stated_duration_s
             )
           ),
         true <- duration_s == ends_at_s - starts_at_s do
      {:ok,
       %{
         "starts_at_s" => starts_at_s,
         "ends_at_s" => ends_at_s,
         "output_step_s" => output_step_s
       }}
    else
      _value -> {:error, {:invalid_identity_projection, :remaining_horizon}}
    end
  rescue
    ArithmeticError -> {:error, {:invalid_identity_projection, :remaining_horizon}}
  end

  defp normalize_horizon_identity(_horizon),
    do: {:error, {:invalid_identity_projection, :remaining_horizon}}

  defp identity_string(value) when is_binary(value) and value != "", do: value
  defp identity_string(_value), do: nil

  defp identity_token(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "" -> nil
      normalized -> normalized
    end
  end

  defp identity_token(_value), do: nil

  defp identity_number(value) when is_number(value) and value >= -1.0e300 and value <= 1.0e300,
    do: value * 1.0

  defp identity_number(_value), do: nil
end
