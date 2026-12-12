defmodule Orbital.Estimation.Evidence do
  @moduledoc """
  Builds a content-addressed orbit determination product from a completed fit.
  Pass `:history` to include filter nodes. Filter evidence requires retained
  observations. Numeric columns default to little-endian binary64 in base64.
  Equal adjacent vector offsets denote an absent observation vector.
  """
  alias Orbital.Estimation.{Result, Problem}
  alias Orbital.Estimation.Filter.Result, as: FilterResult
  alias Orbital.Estimation.Evidence.{Columns, Statistics, Solution, Residuals, FilterHistory}
  alias Orbital.Artifact.Encoding

  def build(result, opts \\ [])

  def build(%FilterResult{configuration: %{history: false}}, _),
    do: {:error, :observations_not_retained}

  def build(result, opts) when is_struct(result, Result) or is_struct(result, FilterResult) do
    batch = is_struct(result, Result)
    encoding = Keyword.get(opts, :encoding, :base64)

    if encoding in [:base64, :json] do
      method = if batch, do: "batch", else: "filter"

      residuals =
        Columns.residuals(result.residuals, Map.get(result, :initial_residuals), method, encoding)

      residuals = label_filter(residuals, result)

      history =
        if !batch and Keyword.get(opts, :history, false),
          do: label_filter(Columns.history(result.nodes, encoding), result)

      references = %{"residuals" => Encoding.content_digest(residuals)}

      references =
        if history,
          do: Map.put(references, "history", Encoding.content_digest(history)),
          else: references

      solution = solution(result, batch, references, Keyword.get(opts, :inputs, []))
      {:ok, %{solution: solution, residuals: residuals, history: history}}
    else
      {:error, :unsupported_encoding}
    end
  end

  defp solution(r, batch, refs, inputs) do
    method =
      cond do
        batch -> "batch"
        r.configuration.smoother -> "filter_smoothed"
        true -> "filter"
      end

    params =
      Enum.map(r.parameter_order, fn id ->
        %{
          id: Encoding.encode_value(id),
          value: Map.fetch!(r.parameters, id),
          unit: Map.get(r.configuration.parameter_units, id, "unidentified")
        }
      end)

    axes = ~w(x y z vx vy vz) ++ Enum.map(params, & &1.id)

    joint = %{
      representation: if(batch, do: "covariance", else: "lower_factor"),
      axes: axes,
      units: ~w(km km km km/s km/s km/s) ++ Enum.map(params, & &1.unit),
      lower:
        List.flatten(
          if(batch, do: Orbital.Foundation.Matrix.pack(r.covariance), else: r.covariance_factor)
        )
    }

    reported =
      if batch do
        r.mapped_covariances
        |> Enum.sort_by(fn {e, _} -> e.seconds_since_j2000 end)
        |> Enum.map(fn {e, p} ->
          %{
            epoch: e,
            state:
              Problem.state_vector(Map.fetch!(r.reporting_states, e)) ++
                Enum.map(params, & &1.value),
            lower: List.flatten(Orbital.Foundation.Matrix.pack(p))
          }
        end)
      else
        epochs = MapSet.new(r.configuration.output_epochs, &(&1.seconds_since_j2000 * 1.0))

        for n <- r.nodes,
            MapSet.member?(epochs, n.epoch.seconds_since_j2000 * 1.0),
            do: %{
              epoch: n.epoch,
              state: Map.get(n, :smoothed, n.filtered),
              lower: List.flatten(Map.get(n, :smoothed_factor, n.covariance_factor))
            }
      end

    hist =
      if batch,
        do:
          Enum.map(
            r.history,
            &Map.take(&1, [
              :cost,
              :wrms,
              :prior_cost,
              :normalized_correction,
              :accepted,
              :edited,
              :invalid
            ])
          ),
        else: []

    %{
      schema_contract: "od_solution.v1",
      method: method,
      state: Problem.state_vector(r.state),
      epoch: r.state.epoch,
      frame: r.state.frame,
      central_body: r.state.frame.center,
      parameters: params,
      joint_covariance: joint,
      reporting_covariances: reported,
      convergence: hist,
      outcome:
        Map.take(r, if(batch, do: [:updates, :evaluations, :termination], else: [:counts])),
      configuration: safe(r.configuration),
      inputs: inputs,
      references: refs,
      summary: Statistics.summary(r.residuals, r.state, axes),
      statistics: Statistics.groups(r.residuals)
    }
    |> Encoding.encode_value()
    |> label_filter(r)
  end

  defp label_filter(product, %FilterResult{method: kind}),
    do: Map.put(product, "filter", Atom.to_string(kind))

  defp label_filter(product, %Result{}), do: product

  defp safe(v) when is_function(v) or is_reference(v) or is_pid(v) or is_port(v),
    do: "unidentified"

  defp safe(v) when is_binary(v), do: if(String.valid?(v), do: v, else: "unidentified")

  defp safe(%mod{} = v)
       when mod in [
              Orbital.Foundation.StateVector,
              Orbital.Foundation.Frame,
              Orbital.Foundation.Epoch,
              Orbital.Foundation.Spacecraft,
              Orbital.Foundation.CentralBody,
              Orbital.Foundation.Ellipsoid
            ] do
    safe(Map.from_struct(v))
  end

  defp safe(%module{}), do: %{"kind" => Atom.to_string(module), "identity" => "unidentified"}
  defp safe(v) when is_map(v), do: Map.new(v, fn {k, x} -> {Encoding.key_string(k), safe(x)} end)
  defp safe(v) when is_tuple(v), do: safe(Tuple.to_list(v))
  defp safe(v) when is_list(v), do: Enum.map(v, &safe/1)
  defp safe(v) when is_atom(v) and v not in [nil, true, false], do: Atom.to_string(v)
  defp safe(v), do: v

  def encode(artifact), do: Encoding.canonical_json(artifact) |> IO.iodata_to_binary()

  def decode(bytes) do
    with {:ok, artifact} <- JSON.decode(bytes), :ok <- validate(artifact), do: {:ok, artifact}
  end

  def validate(%{"schema_contract" => contract} = artifact) do
    spec =
      %{
        "od_solution.v1" => Solution,
        "od_filter_history.v1" => FilterHistory,
        "od_residuals.v1" => Residuals
      }[contract]

    with true <- spec != nil, {:ok, _} <- spec.validate(artifact) do
      if spec == Solution, do: validate_solution(artifact), else: Columns.validate(artifact)
    else
      false -> {:error, :unknown_od_contract}
      error -> error
    end
  end

  def validate(_), do: {:error, :unknown_od_contract}

  defp validate_solution(s) do
    p = s["joint_covariance"]
    n = 6 + length(s["parameters"])
    k = div(n * (n + 1), 2)
    valid = fn xs, len -> is_list(xs) and length(xs) == len and Enum.all?(xs, &is_number/1) end

    if p["representation"] in ~w(covariance lower_factor) and valid.(s["state"], 6) and
         valid.(p["lower"], k) and
         is_list(p["axes"]) and length(p["axes"]) == n and is_list(p["units"]) and
         length(p["units"]) == n and
         Enum.all?(
           s["reporting_covariances"],
           &(valid.(&1["lower"], k) and valid.(&1["state"], n))
         ),
       do: :ok,
       else: {:error, :solution_shape}
  end
end
