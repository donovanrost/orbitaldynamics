defmodule Orbital.Optimization.Search.Local.Input do
  @moduledoc false
  alias Orbital.Artifact.StableIdValidation
  @default_max_alternatives 17
  @max_step_parameters 32
  @max_alternatives_limit 65

  def default_max_alternatives, do: @default_max_alternatives
  def max_step_parameters, do: @max_step_parameters
  def max_alternatives_limit, do: @max_alternatives_limit

  def normalize!(seed_parameters, opts)
      when is_map(seed_parameters) and is_list(opts) do
    parameters = normalize_numeric_map!(seed_parameters, :seed_parameters, allow_empty?: false)
    steps = opts |> required_steps!() |> normalize_steps!()
    bounds = opts |> Keyword.get(:bounds, %{}) |> normalize_bounds!()
    id_prefix = Keyword.get(opts, :id_prefix, "local")
    max_alternatives = Keyword.get(opts, :max_alternatives, @default_max_alternatives)

    validate_options!(parameters, steps, bounds, id_prefix, max_alternatives)

    {parameters, steps, bounds, id_prefix, max_alternatives}
  end

  def normalize!(_seed_parameters, _opts) do
    raise ArgumentError,
          "seed_parameters must be a non-empty numeric map and opts must be a keyword list"
  end

  defp required_steps!(opts) do
    case Keyword.fetch(opts, :steps) do
      {:ok, steps} -> steps
      :error -> raise ArgumentError, "missing required :steps option"
    end
  end

  defp normalize_steps!(steps) do
    steps = normalize_numeric_map!(steps, :steps, allow_empty?: false)

    if Enum.any?(steps, fn {_key, value} -> value <= 0 end) do
      raise ArgumentError, "steps must contain only positive numeric values"
    end

    steps
  end

  defp normalize_numeric_map!(value, label, opts) when is_map(value) do
    allow_empty? = Keyword.fetch!(opts, :allow_empty?)

    entries =
      Enum.map(value, fn {key, number} ->
        {normalize_name!(key, label), number}
      end)

    cond do
      entries == [] and not allow_empty? ->
        raise ArgumentError, "#{label} must be a non-empty map"

      Enum.any?(entries, fn {_key, number} -> not is_number(number) end) ->
        raise ArgumentError, "#{label} must contain only numeric values"

      duplicate_names?(entries) ->
        raise ArgumentError, "#{label} contains duplicate names after key normalization"

      true ->
        Map.new(entries)
    end
  end

  defp normalize_numeric_map!(_value, label, _opts) do
    raise ArgumentError, "#{label} must be a map"
  end

  defp normalize_bounds!(bounds) when is_map(bounds) do
    entries =
      Enum.map(bounds, fn
        {key, {minimum, maximum}} when is_number(minimum) and is_number(maximum) ->
          {normalize_name!(key, :bounds), {minimum, maximum}}

        _entry ->
          raise ArgumentError, "bounds must contain numeric {minimum, maximum} tuples"
      end)

    cond do
      duplicate_names?(entries) ->
        raise ArgumentError, "bounds contains duplicate names after key normalization"

      Enum.any?(entries, fn {_key, {minimum, maximum}} -> minimum > maximum end) ->
        raise ArgumentError, "bounds minimum must be less than or equal to maximum"

      true ->
        Map.new(entries)
    end
  end

  defp normalize_bounds!(_bounds) do
    raise ArgumentError, "bounds must be a map of parameter names to {minimum, maximum} tuples"
  end

  defp normalize_name!(key, label) when is_atom(key),
    do: normalize_name!(Atom.to_string(key), label)

  defp normalize_name!(key, _label) when is_binary(key) do
    if Regex.match?(~r/\A[A-Za-z][A-Za-z0-9_.-]*\z/, key) do
      key
    else
      raise ArgumentError,
            "parameter and score-term names must start with a letter and contain only letters, digits, ., _, or -"
    end
  end

  defp normalize_name!(_key, label) do
    raise ArgumentError, "#{label} keys must be atoms or strings"
  end

  defp duplicate_names?(entries) do
    names = Enum.map(entries, &elem(&1, 0))
    length(names) != length(Enum.uniq(names))
  end

  defp validate_options!(parameters, steps, bounds, id_prefix, max_alternatives) do
    parameter_names = Map.keys(parameters) |> MapSet.new()
    step_names = Map.keys(steps) |> MapSet.new()
    bound_names = Map.keys(bounds) |> MapSet.new()

    cond do
      map_size(steps) > @max_step_parameters ->
        raise ArgumentError, "steps may contain at most #{@max_step_parameters} parameters"

      not MapSet.subset?(step_names, parameter_names) ->
        raise ArgumentError, "steps keys must identify seed parameters"

      not MapSet.subset?(bound_names, parameter_names) ->
        raise ArgumentError, "bounds keys must identify seed parameters"

      not StableIdValidation.valid?(id_prefix) ->
        raise ArgumentError, "id_prefix must be a valid stable ID"

      not is_integer(max_alternatives) or max_alternatives <= 0 or
          max_alternatives > @max_alternatives_limit ->
        raise ArgumentError,
              "max_alternatives must be an integer from 1 through #{@max_alternatives_limit}"

      true ->
        validate_seed_bounds!(parameters, bounds)
    end
  end

  defp validate_seed_bounds!(parameters, bounds) do
    case Enum.find(bounds, fn {parameter, {minimum, maximum}} ->
           value = Map.fetch!(parameters, parameter)
           value < minimum or value > maximum
         end) do
      nil ->
        :ok

      {parameter, _bound} ->
        raise ArgumentError, "seed parameter #{parameter} must be within its declared bound"
    end
  end
end
