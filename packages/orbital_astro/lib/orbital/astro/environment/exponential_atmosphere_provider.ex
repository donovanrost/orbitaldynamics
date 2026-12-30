defmodule Orbital.Astro.Environment.ExponentialAtmosphereProvider do
  @moduledoc """
  Internal single-scale-height atmosphere density provider.

  This adapter is an interface and provenance boundary for drag work. It returns
  a deterministic reference density at a requested altitude. The atmospheric-
  drag evaluator and opt-in scalar two-body-drag and J2-drag propagators consume it.
  """

  @behaviour Orbital.Astro.Environment.Provider

  @behaviour Orbital.Astro.Environment.Atmosphere
  alias Orbital.Foundation.{CentralBody, Vector3}

  def atmosphere_driver, do: __MODULE__
  @impl Orbital.Astro.Environment.Atmosphere
  def prepare_inputs(opts) do
    {radius, opts} = Keyword.pop(opts, :radius_km, CentralBody.earth().equatorial_radius_km)

    with true <- is_number(radius) and radius > 0,
         {:ok, cap} <- configured_capability(opts) do
      {:ok, {radius, parameters(cap), cap},
       %{
         model: :exponential_reference,
         source: cap["source"],
         revision: "1",
         parameters: cap["parameters"],
         time_varying_indices: false
       }}
    else
      false -> {:error, :invalid_reference_radius}
      error -> error
    end
  end

  @impl Orbital.Astro.Environment.Atmosphere
  def validate_inputs(_, _, _), do: :ok
  @impl Orbital.Astro.Environment.Atmosphere
  def stage_inputs({radius, params, _}, _), do: {:ok, {radius, params}}
  @impl Orbital.Astro.Environment.Atmosphere
  def next_change(_, _, _), do: nil
  @impl Orbital.Astro.Environment.Atmosphere
  def partials_method, do: %{density_slope: :analytic}
  @impl Orbital.Astro.Environment.Atmosphere
  def density(%{inputs: {radius, params}}, r) do
    h = Vector3.norm(r) - radius
    if h >= 0, do: density_at_altitude(h, params), else: {:error, {:invalid_state, :altitude_km}}
  rescue
    ArithmeticError -> {:error, {:environment_provider_error, :atmosphere_density_arithmetic}}
  end

  @impl Orbital.Astro.Environment.Atmosphere
  def density_gradient(%{inputs: {_, {_, _, scale}}} = stage, r) do
    with rho when is_number(rho) <- density(stage, r),
         do: {:ok, Vector3.scale(r, -rho / scale / Vector3.norm(r))}
  end

  @impl Orbital.Astro.Environment.Atmosphere
  def evaluate({radius, _, cap}, stage, r) do
    h = Vector3.norm(r) - radius

    with rho when is_number(rho) <- density(stage, r),
         {:ok, product} <- fetch_captured(:atmosphere_density, cap, altitude_km: h),
         do: {:ok, h, Map.put(product, :density_kg_m3, rho)}
  end

  @impl Orbital.Astro.Environment.Provider
  def id, do: "exponential_atmosphere_provider"

  @reference_altitude_km 400.0
  @reference_density_kg_m3 3.89e-12
  @scale_height_km 60.0

  @impl Orbital.Astro.Environment.Provider
  def capabilities do
    %{
      "id" => "environment.provider.atmosphere.exponential_reference",
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "atmosphere_density",
      "model" => "single_scale_height_exponential_atmosphere",
      "source" => "internal_reference_model",
      "validation_level" => "assumption_declared",
      "coverage" => %{
        "starts_at_s" => nil,
        "ends_at_s" => nil,
        "time_scale" => "seconds_since_j2000",
        "coverage_policy" => "all_times"
      },
      "interpolation" => "analytic_single_scale_height",
      "supported_bodies" => ["earth"],
      "network_access" => false,
      "outputs" => ["density_kg_m3", "altitude_km"],
      "parameters" => %{
        "reference_altitude_km" => @reference_altitude_km,
        "reference_density_kg_m3" => @reference_density_kg_m3,
        "scale_height_km" => @scale_height_km
      },
      "known_limits" => [
        "reference atmosphere only",
        "not calibrated to space weather or epoch",
        "consumed only by opt-in scalar two-body-drag and J2-drag propagation"
      ]
    }
  end

  @doc "Analytic density derivative per kilometre for a captured density product."
  @impl true
  def density_slope(%{"density_kg_m3" => rho, "scale_height_km" => h}), do: -rho / h

  @doc false
  def configured_capability(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      configured_capability_for_keyword(opts)
    else
      {:error, {:invalid_option, :atmosphere_provider}}
    end
  end

  def configured_capability(_opts), do: {:error, {:invalid_option, :atmosphere_provider}}

  defp configured_capability_for_keyword(opts) do
    reference_altitude_km =
      Keyword.get(opts, :reference_altitude_km, @reference_altitude_km)

    reference_density_kg_m3 =
      Keyword.get(opts, :reference_density_kg_m3, @reference_density_kg_m3)

    scale_height_km = Keyword.get(opts, :scale_height_km, @scale_height_km)

    with :ok <- validate_number(:reference_altitude_km, reference_altitude_km),
         :ok <- validate_non_negative(:reference_density_kg_m3, reference_density_kg_m3),
         :ok <- validate_positive(:scale_height_km, scale_height_km) do
      {:ok,
       put_in(capabilities(), ["parameters"], %{
         "reference_altitude_km" => reference_altitude_km * 1.0,
         "reference_density_kg_m3" => reference_density_kg_m3 * 1.0,
         "scale_height_km" => scale_height_km * 1.0
       })}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Prepared spherical-altitude density parameters for a validated capability."
  def parameters(%{"parameters" => params}),
    do:
      {params["reference_altitude_km"], params["reference_density_kg_m3"],
       params["scale_height_km"]}

  def density_at_altitude(altitude, {reference, rho, height}),
    do: rho * :math.exp(-(altitude - reference) / height)

  def fetch(kind, opts \\ [])

  @impl Orbital.Astro.Environment.Provider
  def fetch(:atmosphere_density, opts) do
    with {:ok, capability} <- configured_capability(opts) do
      fetch_captured(:atmosphere_density, capability, opts)
    end
  end

  def fetch(kind, _opts), do: {:error, {:unsupported_environment_product, kind}}

  @doc """
  Evaluates density from one explicitly captured capability.

  This is the canonical evaluator used by immutable execution paths. It does
  not call `capabilities/0`, read configuration, or select another provider.
  Callers must capture and validate the capability before repeated evaluation.
  """
  def fetch_captured(kind, capability, opts \\ [])

  def fetch_captured(:atmosphere_density, %{"parameters" => parameters} = capability, opts)
      when is_map(parameters) and is_list(opts) do
    altitude_km = Keyword.get(opts, :altitude_km)
    reference_altitude_km = Map.get(parameters, "reference_altitude_km")
    reference_density_kg_m3 = Map.get(parameters, "reference_density_kg_m3")
    scale_height_km = Map.get(parameters, "scale_height_km")

    with true <- Keyword.keyword?(opts),
         :ok <- validate_number(:altitude_km, altitude_km),
         :ok <- validate_number(:reference_altitude_km, reference_altitude_km),
         :ok <- validate_non_negative(:reference_density_kg_m3, reference_density_kg_m3),
         :ok <- validate_positive(:scale_height_km, scale_height_km),
         provider_id when is_binary(provider_id) <- Map.get(capability, "id"),
         model when is_binary(model) <- Map.get(capability, "model") do
      inputs = {reference_altitude_km, reference_density_kg_m3, scale_height_km}
      density = density_at_altitude(altitude_km, inputs)
      {:ok, density_product(provider_id, model, altitude_km, density, inputs)}
    else
      false -> {:error, {:invalid_option, :captured_atmosphere}}
      {:error, reason} -> {:error, reason}
      _value -> {:error, {:invalid_option, :captured_atmosphere}}
    end
  rescue
    ArithmeticError -> {:error, {:environment_provider_error, :atmosphere_density_arithmetic}}
  end

  def fetch_captured(:atmosphere_density, _capability, _opts),
    do: {:error, {:invalid_option, :captured_atmosphere}}

  def fetch_captured(kind, _capability, _opts),
    do: {:error, {:unsupported_environment_product, kind}}

  @doc false
  @compile {:inline, density_product: 5}
  def density_product(
        provider_id,
        model,
        altitude_km,
        density,
        {reference_altitude_km, reference_density_kg_m3, scale_height_km}
      ) do
    %{
      "provider_id" => provider_id,
      "model" => model,
      "altitude_km" => altitude_km * 1.0,
      "density_kg_m3" => density,
      "reference_altitude_km" => reference_altitude_km * 1.0,
      "reference_density_kg_m3" => reference_density_kg_m3 * 1.0,
      "scale_height_km" => scale_height_km * 1.0,
      "force_model_status" => "consumed_by_opt_in_two_body_drag_and_j2_drag_propagators"
    }
  end

  defp validate_number(_field, value) when is_number(value), do: :ok
  defp validate_number(field, _value), do: {:error, {:invalid_option, field}}

  defp validate_non_negative(_field, value) when is_number(value) and value >= 0.0, do: :ok
  defp validate_non_negative(field, _value), do: {:error, {:invalid_option, field}}

  defp validate_positive(_field, value) when is_number(value) and value > 0.0, do: :ok
  defp validate_positive(field, _value), do: {:error, {:invalid_option, field}}
end
