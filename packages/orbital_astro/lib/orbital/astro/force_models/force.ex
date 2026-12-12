defmodule Orbital.Astro.ForceModels.Force do
  @moduledoc """
  A contribution prepared once per configuration. Accelerations are km/s² in
  the session frame at absolute seconds since J2000 on its declared scale.
  The preparation context is the scenario template. A domain failure returns
  a two-tuple `{:error, reason}`. A three-tuple represents an acceleration vector.
  Callbacks are pure. A rejected integration stage can be evaluated again.
  """
  alias Orbital.Foundation.Vector3
  @callback prepare(term(), map()) :: {:ok, term()} | {:error, term()}
  @callback acceleration(term(), number(), Vector3.t(), Vector3.t(), term()) ::
              Vector3.t() | {:error, term()}
  @callback describe(term()) :: map()

  @type matrix3 ::
          {float(), float(), float(), float(), float(), float(), float(), float(), float()}
  @callback partials(term(), number(), Vector3.t(), Vector3.t(), term(), [atom()]) ::
              {Vector3.t(), matrix3(), matrix3() | nil, [Vector3.t()]} | {:error, term()}
  @callback prepare_partials(term(), atom()) :: {:ok, term(), term()} | {:error, term()}
  @doc "Prepare only the requested outputs when derivative tables have material cost."
  @callback prepare(term(), map(), :acceleration | :partials | :both) ::
              {:ok, term()} | {:error, term()}
  @doc "Compact checkpoint input for a force whose prepared identity covers its configuration."
  @callback binding(term()) :: term()
  @doc "Check an item-specific integration interval after its initial epoch is known."
  @callback validate_span(term(), number(), number()) :: :ok | {:error, term()}
  @optional_callbacks validate_span: 3, partials: 6, prepare_partials: 2, prepare: 3, binding: 1

  def binding_specs(specs, forces) do
    Enum.zip_with(specs, forces, fn {module, _} = spec, {module, prepared} ->
      if function_exported?(module, :binding, 1),
        do: {module, module.binding(prepared)},
        else: spec
    end)
  end

  def prepare_all(specs, context), do: prepare_all(specs, context, :both)

  def prepare_all([_ | _] = specs, context, outputs) do
    Enum.reduce_while(specs, {:ok, []}, fn
      {module, config}, {:ok, prepared} when is_atom(module) ->
        with {:module, _} <- Code.ensure_loaded(module),
             true <-
               function_exported?(module, :prepare, 2) and
                 function_exported?(module, :acceleration, 5) and
                 function_exported?(module, :describe, 1),
             {:ok, value} <- prepare_force(module, config, context, outputs) do
          {:cont, {:ok, [{module, value} | prepared]}}
        else
          {:error, reason} -> {:halt, {:error, reason}}
          _ -> {:halt, {:error, :invalid_force}}
        end

      _, _ ->
        {:halt, {:error, :invalid_force}}
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      error -> error
    end
  end

  def prepare_all(_, _, _), do: {:error, :invalid_force_list}

  defp prepare_force(module, config, context, outputs) do
    if function_exported?(module, :prepare, 3),
      do: module.prepare(config, context, outputs),
      else: module.prepare(config, context)
  end

  def compile([{mod, p}]), do: fn t, r, v -> mod.acceleration(p, t, r, v, nil) end

  def compile([first | rest]) do
    Enum.reduce(rest, compile([first]), fn {mod, p}, previous ->
      fn t, r, v ->
        with {_, _, _} = a <- previous.(t, r, v),
             {_, _, _} = b <- mod.acceleration(p, t, r, v, nil),
             do: Vector3.add(a, b)
      end
    end)
  end
end
