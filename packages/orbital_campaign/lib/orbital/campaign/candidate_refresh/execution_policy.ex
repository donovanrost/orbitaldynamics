defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy do
  @moduledoc """
  Immutable policy for the opt-in executable candidate-refresh bundle.

  The policy is captured from explicit spacecraft, station, state, and horizon
  inputs plus fixed built-in module capabilities. The resulting document is
  JSON-serializable and carries a canonical SHA-256 fingerprint. Callers never
  select a module dynamically; the executable runner calls the allowlisted
  modules directly.
  """

  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Orientation
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Document
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Executables
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Identity
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Inputs
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.JsonTerms
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @bundle_id Spec.bundle_id()
  @evidence_key Spec.evidence_key()
  @execution_mode Spec.execution_mode()
  @external_case_id Spec.external_case_id()
  @model_limits Spec.model_limits()
  @request_top_level_keys Spec.request_top_level_keys()
  @reserved_key Spec.reserved_key()

  @enforce_keys [:document]
  defstruct [:document, :orientation]

  @type t :: %__MODULE__{document: map(), orientation: map() | nil}

  @doc "Returns the only executable bundle supported by this runner."
  def bundle_id, do: @bundle_id

  @doc "Returns the reserved model-assumptions key used to bind refresh identity."
  def reserved_key, do: @reserved_key

  @doc false
  def evidence_key, do: @evidence_key

  @doc "Returns the fixed offline execution mode."
  def execution_mode, do: @execution_mode

  @doc "Returns the Domain 18 external-truth case referenced by the bundle."
  def external_case_id, do: @external_case_id

  @doc "Returns the executable bundle's declared limits."
  def model_limits, do: @model_limits

  @doc """
  Losslessly normalizes one public JSON-shaped input.

  Plain maps may use atom or UTF-8 binary keys, but two keys that normalize to
  the same JSON key are rejected before a normalized map is constructed.
  Values are limited to JSON-safe scalars, proper lists, and plain maps.
  """
  def normalize_json_input(value), do: JsonTerms.normalize_public_value(value, "$")

  @doc false
  def validate_json_term(value) do
    case JsonTerms.normalize_root(value, "$", :artifact) do
      {:ok, _normalized} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def validate_serialized_json_term(value) do
    case JsonTerms.normalize_root(value, "$", :serialized) do
      {:ok, _normalized} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def canonical_sort_key(value) do
    case normalize_json_input(value) do
      {:ok, normalized} -> normalized |> JsonTerms.canonical_term() |> :erlang.term_to_binary()
      {:error, _reason} -> raise ArgumentError, "invalid canonical input"
    end
  end

  @doc false
  def canonical_sha256(value) do
    with {:ok, normalized} <- normalize_json_input(value) do
      {:ok,
       normalized
       |> JsonTerms.canonical_term()
       |> :erlang.term_to_binary()
       |> then(&:crypto.hash(:sha256, &1))
       |> Base.encode16(case: :lower)}
    end
  end

  @doc false
  def candidate_source_window_bindings(access_windows) when is_list(access_windows) do
    access_windows
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn
      {%{} = window, index}, {:ok, acc} ->
        case Executables.candidate_source_window_binding(window, index) do
          {:ok, binding} -> {:cont, {:ok, [binding | acc]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end

      {_window, index}, _acc ->
        {:halt, {:error, {:invalid_access_window_binding, index}}}
    end)
    |> case do
      {:ok, bindings} -> {:ok, Enum.reverse(bindings)}
      {:error, reason} -> {:error, reason}
    end
  end

  def candidate_source_window_bindings(_access_windows),
    do: {:error, {:invalid_access_window_binding, :collection}}

  @doc false
  def verify_executable_modules(%__MODULE__{document: document}),
    do: verify_executable_modules(document)

  def verify_executable_modules(%{} = document) do
    expected = Map.get(document, "executable_beam_digests")

    with {:ok, actual} <- Executables.current_executable_beam_digests(),
         true <- is_map(expected) do
      case Enum.find(Executables.executable_modules(), fn {name, _module} ->
             Map.get(expected, name) != Map.get(actual, name)
           end) do
        nil -> :ok
        {name, _module} -> {:error, {:execution_policy_drift, {:executable_beam_digest, name}}}
      end
    else
      false -> {:error, {:execution_policy_drift, :executable_beam_digests}}
      {:error, reason} -> {:error, reason}
    end
  end

  def verify_executable_modules(_document),
    do: {:error, {:execution_policy_drift, :executable_beam_digests}}

  @doc """
  Validates and normalizes the caller-controlled portion of a policy request.

  This phase does not read module capabilities. It is used by the runner before
  capture so input and selection errors are reported at the validation stage.
  """
  def validate_request(input) do
    with {:ok, map} <- Inputs.input_map(input, Inputs.policy_normalization_mode(input)),
         :ok <- Inputs.reject_unknown_keys(map, @request_top_level_keys, :execution_policy),
         :ok <- Identity.validate_execution_identity_aliases(map, "$"),
         :ok <- Identity.validate_serialized_execution_identity_surfaces(map),
         :ok <- Inputs.validate_network_assertion(map),
         :ok <- Inputs.reject_campaign_provider(map),
         {:ok, bundle_id} <-
           Inputs.alias_value(
             map,
             ~w(bundle bundle_id execution_bundle execution_bundle_id),
             @bundle_id,
             :bundle_id
           ),
         :ok <- Inputs.require_equal(bundle_id, @bundle_id, {:unsupported_bundle, bundle_id}),
         {:ok, spacecraft_input} <- Inputs.alias_value(map, ["spacecraft"], nil, :spacecraft),
         {:ok, station_input} <-
           Inputs.alias_value(map, ["ground_station"], nil, :ground_station),
         {:ok, spacecraft} <- Inputs.normalize_optional_spacecraft(spacecraft_input),
         {:ok, ground_station} <- Inputs.normalize_optional_station(station_input),
         {:ok, initial_state_input} <-
           Inputs.alias_value(map, ["initial_state"], nil, :initial_state),
         {:ok, initial_state} <- Inputs.normalize_optional_initial_state(initial_state_input),
         {:ok, coverage_input} <- Inputs.alias_value(map, ["coverage"], nil, :coverage),
         {:ok, coverage} <- Inputs.normalize_optional_coverage(coverage_input),
         {:ok, refresh_identity_input} <-
           Inputs.alias_value(map, ["refresh_identity_input"], nil, :refresh_identity_input),
         {:ok, refresh_identity_input} <-
           Inputs.normalize_optional_refresh_identity(refresh_identity_input),
         :ok <-
           Identity.validate_refresh_execution_identity_surfaces(
             refresh_identity_input,
             "$.refresh_identity_input"
           ) do
      {:ok,
       %{
         bundle_id: bundle_id,
         spacecraft: spacecraft,
         ground_station: ground_station,
         initial_state: initial_state,
         coverage: coverage,
         refresh_identity_input: refresh_identity_input,
         raw: map
       }}
    end
  end

  @doc """
  Captures one immutable, offline execution policy.

  The request must include normalized-equivalent spacecraft, ground-station,
  initial-state and coverage values, and a digest-pinned `eop` source covering
  the interpolation stencil. A previously serialized policy may also
  be supplied; every captured capability, revision, coverage record, and the
  fingerprint must still match the current fixed bundle.
  """
  def capture(input) do
    with {:ok, request} <- validate_request(input),
         :ok <- Document.require_capture_inputs(request),
         {:ok, orientation} <- capture_orientation(request),
         {:ok, rotation} <- capture_rotation(request.raw),
         {:ok, document} <-
           Document.build_document(
             Map.merge(request, %{orientation: orientation, rotation: rotation})
           ),
         :ok <- Document.validate_assertions(request.raw, document) do
      {:ok, %__MODULE__{document: document, orientation: orientation}}
    end
  end

  defp capture_orientation(request) do
    case Orientation.capture(request.raw["eop"], request.coverage) do
      {:error, reason} -> {:error, {:earth_orientation, reason}}
      ok -> ok
    end
  end

  defp capture_rotation(
         %{"propagation" => %{"drag" => %{"atmosphere_co_rotation" => %{"rate_rad_s" => rate}}}} =
           raw
       ) do
    if Map.has_key?(raw, "co_rotation_rate_rad_s"),
      do: {:error, {:duplicate_aliases, :co_rotation_rate_rad_s}},
      else: J2Drag.co_rotation(rate)
  end

  defp capture_rotation(raw),
    do: J2Drag.co_rotation(Map.get(raw, "co_rotation_rate_rad_s", 7.2921150e-5))

  @doc "Returns the JSON-serializable captured policy document."
  def serialize(%__MODULE__{document: document}), do: document

  @doc "Returns the captured policy fingerprint."
  def fingerprint(%__MODULE__{document: document}), do: Map.fetch!(document, "policy_fingerprint")

  def fingerprint(%{} = document) do
    case normalize_json_input(document) do
      {:ok, normalized} ->
        JsonTerms.fingerprint_normalized(normalized)

      {:error, _reason} ->
        raise ArgumentError, "invalid policy fingerprint input"
    end
  end

  @doc "Revalidates a serialized policy against the fixed bundle and its fingerprint."
  def validate_serialized(%{} = document) do
    with {:ok, normalized} <- JsonTerms.normalize_serialized_value(document, "$"),
         {:ok, policy} <- capture(normalized) do
      if serialize(policy) === normalized,
        do: :ok,
        else: {:error, :captured_policy_drift}
    end
  end

  def validate_serialized(_document), do: {:error, :invalid_execution_policy}

  defdelegate validate_refresh_execution_identity_surfaces(value), to: Identity
  defdelegate validate_refresh_execution_identity_surfaces(value, path), to: Identity
  defdelegate validate_refresh_identity_aliases(refresh, initial_state, coverage), to: Identity
end
