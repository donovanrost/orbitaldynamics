defmodule OrbitalDynamics.Artifact.Contract do
  @moduledoc """
  Behaviour and validation engine for executable artifact contracts.

  A contract module owns one or more named contracts. It declares each
  contract's specification with `c:contracts/0` and checks artifacts with
  `c:validate_contract/3`. The module that produces an artifact validates it with
  `validate/3` against its own contract module, so validation never needs the
  full `OrbitalDynamics.Schema` catalogue.

  `OrbitalDynamics.Schema` composes every contract module into the public
  catalogue and adds contract inference for loosely identified artifacts through
  `run/4`.
  """

  alias OrbitalDynamics.Artifact.{JsonSafety, PrimitiveValidation}

  @typedoc "A validation issue row: severity, JSONPath-like path and message."
  @type issue :: %{String.t() => String.t()}

  @typedoc "A contract specification as published by `OrbitalDynamics.Schema`."
  @type spec :: %{String.t() => term()}

  @type report :: %{String.t() => term()}

  @doc "Returns the contract specifications this module owns, keyed by contract name."
  @callback contracts() :: %{optional(String.t()) => spec()}

  @doc "Returns validation issues for `artifact`, a map, under contract `name`."
  @callback validate_contract(name :: String.t(), spec :: spec(), artifact :: map()) :: [issue()]

  @doc """
  Adjusts a finished report, for example to bound its size.

  The default leaves the report unchanged and requires issues to be JSON-safe.
  """
  @callback fit_report(name :: String.t(), report :: report()) :: report()

  @optional_callbacks fit_report: 2

  @validation_options [:contract, :schema_contract, :validation_mode, :artifact_path]
  @selector_options [:contract, :schema_contract]

  @doc """
  Validates `artifact` against a contract owned by `module`.

  The contract is selected with the `:schema_contract` (or `:contract`) option,
  or from the artifact's own `"schema_contract"` field. Returns `{:ok, report}`
  when the artifact has no errors and `{:error, report}` otherwise.
  """
  @spec validate(term(), module(), keyword()) :: {:ok, report()} | {:error, report()}
  def validate(artifact, module, opts \\ []) when is_atom(module) do
    run(artifact, opts, &fetch_from(module, &1), &resolve_named/2)
  end

  @doc """
  Validation engine shared by `validate/3` and the `OrbitalDynamics.Schema` catalogue.

  `fetch` maps a contract name to `{:ok, module, spec}` or `:error`. `resolve`
  receives the artifact and options and returns `{:ok, contract_name, artifact}`,
  possibly unwrapping a nested artifact, or `{:error, reason}`.
  """
  @spec run(term(), keyword(), (String.t() -> {:ok, module(), spec()} | :error), fun()) ::
          {:ok, report()} | {:error, report()}
  def run(artifact, opts, fetch, resolve)
      when is_function(fetch, 1) and is_function(resolve, 2) do
    case validate_options(opts) do
      {:ok, requested_contract} ->
        validate_input(artifact, opts, requested_contract, fetch, resolve)

      {:error, issue} ->
        {:error, failure_report(:null, issue)}
    end
  rescue
    _error -> {:error, failure_report(:null, error("$", "artifact validation failed safely"))}
  catch
    _kind, _reason ->
      {:error, failure_report(:null, error("$", "artifact validation failed safely"))}
  end

  @doc "Default check for contracts that only require top-level fields."
  @spec require_fields(spec(), map()) :: [issue()]
  def require_fields(spec, artifact),
    do: PrimitiveValidation.require_fields([], "$", artifact, spec["required_fields"])

  defp validate_input(artifact, _opts, requested_contract, _fetch, _resolve)
       when not is_map(artifact) do
    {:error, failure_report(requested_contract, error("$", "artifact must be a map"))}
  end

  defp validate_input(artifact, opts, requested_contract, fetch, resolve) do
    with :ok <- validate_embedded_selector(artifact),
         {:ok, contract_name, artifact} <- resolve.(artifact, opts) do
      validate_named(contract_name, artifact, fetch)
    else
      {:error, reason} when is_binary(reason) ->
        {:error, failure_report(requested_contract, error("$", reason))}

      {:error, %{} = issue} ->
        {:error, failure_report(requested_contract, issue)}
    end
  end

  defp validate_named(contract_name, artifact, fetch) do
    case fetch.(contract_name) do
      {:ok, module, spec} when is_atom(module) and is_map(spec) ->
        contract_name
        |> contract_issues(module, spec, artifact)
        |> normalize_issues()
        |> report(contract_name, module, spec)

      :error ->
        {:error,
         failure_report(contract_name, error("$", "unknown schema contract: #{contract_name}"))}
    end
  end

  defp contract_issues(contract_name, module, spec, artifact) do
    if is_map(artifact),
      do: module.validate_contract(contract_name, spec, artifact),
      else: [error("$", "artifact must be a map")]
  rescue
    _error -> [error("$", "schema validator rejected malformed input safely")]
  catch
    _kind, _reason -> [error("$", "schema validator rejected malformed input safely")]
  end

  defp normalize_issues(issues) do
    if valid_issue_list?(issues),
      do: issues,
      else: [malformed_issues()]
  end

  # A finished report must be JSON-safe. Contracts whose issue lists can grow
  # beyond the JSON safety limits implement `c:fit_report/2` to bound them.
  defp report(issues, contract_name, module, spec) do
    report =
      issues
      |> build_report(contract_name, spec)
      |> fit(contract_name, module)

    report =
      if JsonSafety.errors(report) == [],
        do: report,
        else: build_report([malformed_issues()], contract_name, spec)

    if report["status"] == "pass", do: {:ok, report}, else: {:error, report}
  end

  defp build_report(issues, contract_name, spec) do
    errors = Enum.filter(issues, &(&1["severity"] == "error"))

    %{
      "schema_contract" => contract_name,
      "artifact_family" => spec["artifact_family"],
      "schema_version" => spec["schema_version"],
      "status" => if(errors == [], do: "pass", else: "fail"),
      "errors" => errors,
      "warnings" => Enum.filter(issues, &(&1["severity"] == "warning"))
    }
  end

  defp fit(report, contract_name, module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :fit_report, 2),
      do: module.fit_report(contract_name, report),
      else: report
  end

  defp malformed_issues, do: error("$", "schema validator returned malformed issues")

  defp fetch_from(module, name) do
    case Map.fetch(module.contracts(), name) do
      {:ok, spec} -> {:ok, module, spec}
      :error -> :error
    end
  end

  defp resolve_named(artifact, opts) do
    case Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract) ||
           Map.get(artifact, "schema_contract") do
      name when is_binary(name) -> {:ok, name, artifact}
      _missing -> {:error, "could not infer schema contract from artifact"}
    end
  end

  defp validate_options(opts) do
    with {:ok, entries} <- collect_options(opts, 0, []),
         :ok <- reject_duplicate_options(entries),
         :ok <- reject_conflicting_selectors(entries),
         :ok <- validate_context_options(entries) do
      requested_contract(entries)
    end
  end

  defp collect_options([], _count, entries), do: {:ok, Enum.reverse(entries)}

  defp collect_options([_entry | _tail], count, _entries)
       when count >= length(@validation_options),
       do: option_error("$.options", "contains too many validation options")

  defp collect_options([{key, value} | tail], count, entries)
       when is_atom(key) and key in @validation_options do
    collect_options(tail, count + 1, [{key, value} | entries])
  end

  defp collect_options([_entry | _tail], _count, _entries),
    do: option_error("$.options", "must contain only supported keyword entries")

  defp collect_options(_improper, _count, _entries),
    do: option_error("$.options", "must be a proper keyword list")

  defp reject_duplicate_options(entries) do
    keys = Enum.map(entries, &elem(&1, 0))

    if length(keys) == length(Enum.uniq(keys)),
      do: :ok,
      else: option_error("$.options", "must not contain duplicate options")
  end

  defp reject_conflicting_selectors(entries) do
    keys = MapSet.new(Enum.map(entries, &elem(&1, 0)))

    if MapSet.member?(keys, :contract) and MapSet.member?(keys, :schema_contract),
      do: option_error("$.options", "must declare only one contract selector"),
      else: :ok
  end

  defp validate_context_options(entries) do
    Enum.reduce_while(entries, :ok, fn
      {key, value}, :ok when key in [:validation_mode, :artifact_path] ->
        if is_binary(value) and value != "" and String.valid?(value),
          do: {:cont, :ok},
          else: {:halt, option_error("$.options.#{key}", "must be a non-empty UTF-8 string")}

      {_key, _value}, :ok ->
        {:cont, :ok}
    end)
  end

  defp requested_contract(entries) do
    case Enum.filter(entries, fn {key, _value} -> key in @selector_options end) do
      [] ->
        {:ok, nil}

      [{_key, value}] when is_binary(value) and value != "" ->
        if String.valid?(value),
          do: {:ok, value},
          else: option_error("$.schema_contract", "must be a valid UTF-8 string")

      _entries ->
        option_error("$.schema_contract", "must be a non-empty UTF-8 string")
    end
  end

  defp validate_embedded_selector(%{"schema_contract" => selector})
       when is_binary(selector) and selector != "" do
    if String.valid?(selector),
      do: :ok,
      else: option_error("$.schema_contract", "must be a valid UTF-8 string")
  end

  defp validate_embedded_selector(%{"schema_contract" => _selector}),
    do: option_error("$.schema_contract", "must be a non-empty UTF-8 string")

  defp validate_embedded_selector(_artifact), do: :ok

  defp valid_issue_list?(issues) do
    proper_list?(issues) and
      Enum.all?(issues, fn
        %{"severity" => severity, "path" => path, "message" => message} ->
          severity in ["error", "warning"] and is_binary(path) and String.valid?(path) and
            is_binary(message) and String.valid?(message)

        _issue ->
          false
      end)
  end

  defp option_error(path, message), do: {:error, error(path, message)}

  defp error(path, message), do: PrimitiveValidation.error(path, message)

  defp failure_report(requested_contract, errors) when is_list(errors) do
    report = %{
      "schema_contract" => requested_contract || :null,
      "artifact_family" => :null,
      "schema_version" => :null,
      "status" => "fail",
      "errors" => errors,
      "warnings" => []
    }

    if JsonSafety.errors(report) == [], do: report, else: compact_failure_report()
  end

  defp failure_report(requested_contract, error), do: failure_report(requested_contract, [error])

  defp compact_failure_report do
    %{
      "schema_contract" => :null,
      "artifact_family" => :null,
      "schema_version" => :null,
      "status" => "fail",
      "errors" => [
        error("$", "artifact validation envelope truncated to remain within JSON safety limits")
      ],
      "warnings" => []
    }
  end

  defp proper_list?([]), do: true
  defp proper_list?([_head | tail]), do: proper_list?(tail)
  defp proper_list?(_value), do: false
end
