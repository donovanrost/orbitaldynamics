defmodule Orbital.Astro.ForceModels.AtmosphericDrag do
  @moduledoc """
  Deterministic atmospheric-drag acceleration at one orbital state.

  TwoBodyDrag, J2Drag and the composable numerical propagator combine spacecraft
  ballistic properties with the configured density provider. The spherical
  exponential preset uses constant-rate co-rotation. Spatial drivers use the
  instantaneous body pole and neglect winds and pole motion within a stage.
  """

  alias Orbital.Astro.Environment
  alias Environment.Atmosphere

  alias Orbital.Astro.Environment.{ConstantEarthRotationProvider, ExponentialAtmosphereProvider}

  alias Orbital.Foundation.{CentralBody, Frame, Spacecraft, StateVector, Vector3}

  @default_atmosphere_provider ExponentialAtmosphereProvider

  @doc """
  Declares the force-model inputs, outputs, and current fidelity limits.
  """
  def capabilities do
    %{
      force_model: :atmospheric_drag,
      model: :co_rotating_atmospheric_drag,
      validation_level: :provider_dependent,
      supported_bodies: [:earth],
      supported_frames: [:eci_j2000],
      default_atmosphere_provider: "environment.provider.atmosphere.exponential_reference",
      rotation_conventions: [:constant_rate_co_rotation, :frozen_pole_co_rotation],
      public_facades: [:atmospheric_drag_acceleration],
      inputs: [
        :state_position_km,
        :state_velocity_km_s,
        :spacecraft_mass_kg,
        :drag_area_m2,
        :drag_coefficient,
        :atmosphere_density_kg_m3
      ],
      outputs: [
        :acceleration_km_s2,
        :acceleration_magnitude_km_s2,
        :relative_velocity_km_s,
        :density_provider_provenance
      ],
      atmosphere_models: [:exponential_reference, :nrlmsise00],
      known_limits: [
        :not_integrated_by_accelerated_propagators,
        :frozen_pole_co_rotation,
        :no_winds,
        :fixed_drag_area_and_coefficient,
        :not_flight_certified
      ]
    }
  end

  @doc """
  Returns the limits of the registered scalar reference-model validation record.
  """
  def model_limits do
    ["standalone_evaluator_two_body_drag_and_j2_drag_propagators_only" | reference_limits()]
  end

  defp reference_limits do
    [
      :not_integrated_by_accelerated_propagators,
      :constant_earth_rotation,
      :no_winds,
      :fixed_drag_area_and_coefficient,
      :reference_atmosphere_not_space_weather_calibrated,
      :not_flight_certified
    ]
    |> Enum.map(&Atom.to_string/1)
  end

  @doc """
  Evaluates atmospheric-drag acceleration for one state and spacecraft.

  The optional `:atmosphere_provider` may be a provider module or a
  `{provider_module, provider_opts}` tuple. The provider must declare Earth and
  `density_kg_m3` request coverage through the environment-provider contract.
  """
  def evaluate(state, spacecraft, central_body, opts \\ [])

  def evaluate(
        %StateVector{} = state,
        %Spacecraft{} = spacecraft,
        %CentralBody{} = central_body,
        opts
      )
      when is_list(opts) do
    context = %{central_body: central_body, spacecraft: spacecraft, initial_state: state}
    with {:ok, prepared} <- prepare(opts, context), do: evidence(prepared, state)
  end

  def evaluate(_state, _spacecraft, _central_body, _opts),
    do: {:error, {:invalid_input, :atmospheric_drag}}

  @doc false
  def evidence(p, state) do
    with {:ok,
          {altitude_km, density_kg_m3, atmosphere_velocity_km_s, relative_velocity_km_s,
           acceleration_km_s2, density_product}} <-
           evidence_terms(
             p,
             Orbital.Foundation.Epoch.to_seconds(state.epoch),
             state.position_km,
             state.velocity_km_s
           ) do
      {model, validation} =
        case p.atmosphere do
          %{driver: Orbital.Astro.Environment.MsisAtmosphere} ->
            {:nrlmsise00, :nrl_and_orekit_compared}

          _ ->
            {:co_rotating_reference_atmosphere_drag, :educational}
        end

      {:ok,
       %{
         model: model,
         validation_level: validation,
         altitude_km: altitude_km,
         density_kg_m3: density_kg_m3,
         spacecraft_mass_kg: p.mass * 1.0,
         drag_area_m2: p.area * 1.0,
         drag_coefficient: p.cd * 1.0,
         atmosphere_velocity_km_s: atmosphere_velocity_km_s,
         relative_velocity_km_s: relative_velocity_km_s,
         relative_speed_km_s: Vector3.norm(relative_velocity_km_s),
         acceleration_km_s2: acceleration_km_s2,
         acceleration_magnitude_km_s2: Vector3.norm(acceleration_km_s2),
         atmosphere_density_product: density_product,
         atmosphere_provider_id: p.capability["id"],
         atmosphere_provider_model: density_product["model"] || p.capability["model"],
         earth_rotation_provider_id: p.rotation_product["provider_id"],
         earth_rotation_model: p.rotation_product["model"],
         earth_rotation_rate_rad_s: p.rotation,
         model_limits:
           if(p.atmosphere,
             do: Enum.map(capabilities().known_limits, &Atom.to_string/1),
             else: ["spherical_reference_altitude" | reference_limits()]
           ),
         assumptions: %{
           force_model: :atmospheric_drag,
           atmosphere_rotation:
             if(p.atmosphere, do: :frozen_pole_co_rotation, else: :constant_rate_co_rotation),
           density_interpolation: p.capability["interpolation"],
           frame: state.frame.name,
           position_unit: :kilometer,
           velocity_unit: :kilometer_per_second,
           acceleration_unit: :kilometer_per_second_squared
         }
       }}
    end
  end

  # Integer coordinates can accumulate a dot product in arbitrary precision.
  # Keep that arithmetic and all provider callbacks on the reference path.
  defguardp float_vector(v)
            when is_float(elem(v, 0)) and is_float(elem(v, 1)) and is_float(elem(v, 2))

  defguardp scalar(x)
            when is_float(x) or (is_integer(x) and abs(x) <= 9_007_199_254_740_992)

  defp evidence_terms(
         %{provider: ExponentialAtmosphereProvider, atmosphere: nil, exponential: {_, _, _}} = p,
         t,
         r,
         v
       )
       when float_vector(r) and float_vector(v) and scalar(p.radius) and scalar(p.mass) and
              scalar(p.area) and scalar(p.cd) do
    if Orbital.Foundation.Arguments.finite_number?(t) and
         Environment.Provider.time_span_covered?(p.capability["coverage"], t, t) do
      case __MODULE__.Native.drag_terms(
             r,
             v,
             p.exponential,
             {p.radius * 1.0, p.rotation},
             {p.mass, p.area * 1.0, p.cd * 1.0}
           ) do
        {:ok, {h, rho, air, u, a}} ->
          product =
            ExponentialAtmosphereProvider.density_product(
              p.capability["id"],
              p.capability["model"],
              h,
              rho,
              p.exponential
            )

          {:ok, {h, rho, air, u, a, product}}

        {:error, :negative_altitude} ->
          {:error, {:invalid_state, :altitude_km}}

        {:error, :density_arithmetic} ->
          {:error, {:environment_provider_error, :atmosphere_density_arithmetic}}

        {:error, reason} when reason in [:non_finite, :invalid_configuration] ->
          # Preserve the scalar exception boundary outside provider arithmetic.
          terms(p, t, r, v)
      end
    else
      terms(p, t, r, v)
    end
  end

  defp evidence_terms(p, t, r, v), do: terms(p, t, r, v)

  defmodule Prepared do
    @moduledoc false
    @enforce_keys [:density_at, :radius, :mass, :area, :cd, :rotation, :capability]
    defstruct @enforce_keys ++
                [
                  :rotation_product,
                  :provider,
                  :slope_method,
                  :atmosphere,
                  :original_opts,
                  :exponential,
                  :maximum_density
                ]
  end

  @doc false
  def prepared_from_density(density_at, radius, mass, area, cd, rotation, capability) do
    %Prepared{
      density_at: density_at,
      radius: radius,
      mass: mass,
      area: area,
      cd: cd,
      rotation: rotation,
      capability: capability
    }
  end

  @behaviour Orbital.Astro.ForceModels.Force
  def id, do: "atmospheric_drag"

  @impl true
  def reference_mass_kg(p), do: p.mass

  @impl true
  def prepare(opts, %{central_body: body, spacecraft: craft, initial_state: state} = context)
      when is_list(opts) do
    with :ok <- validate_options(opts),
         :ok <- validate_central_body(body),
         :ok <- validate_state_vector(state),
         :ok <- validate_state_frame(state, body),
         {:ok, mass} <- spacecraft_mass(craft),
         :ok <- validate_positive(:spacecraft_mass_kg, mass),
         :ok <- validate_spacecraft_non_negative(:drag_area_m2, craft.area_m2),
         :ok <- validate_spacecraft_non_negative(:drag_coefficient, craft.drag_coefficient),
         {:ok, prepared} <-
           prepare_density(opts, state, body, mass, craft),
         :ok <-
           validate_span(
             prepared,
             Orbital.Foundation.Epoch.to_seconds(state.epoch),
             Orbital.Foundation.Epoch.to_seconds(state.epoch) + Map.get(context, :duration_s, 0)
           ) do
      {:ok, %{prepared | original_opts: opts}}
    end
  end

  def prepare(_, _), do: {:error, :invalid_drag_configuration}

  defp prepare_density(opts, state, body, mass, craft) do
    provider = Keyword.get(opts, :atmosphere_provider, @default_atmosphere_provider)

    case Atmosphere.driver(provider) do
      nil ->
        legacy_density(opts, state, body, mass, craft)

      driver ->
        {module, config} = provider

        config =
          if driver == ExponentialAtmosphereProvider,
            do: Keyword.put(config, :radius_km, body.equatorial_radius_km),
            else: config

        with {:ok, atm} <- Atmosphere.prepare(driver, config, state.epoch) do
          model = to_string(atm.description.model)

          cap = %{
            "id" => "environment.provider.atmosphere." <> model,
            "model" => model,
            "interpolation" => "empirical"
          }

          rotation = %{
            "provider_id" => "environment.provider.earth_rotation.body_frame",
            "model" => "frozen_body_pole"
          }

          {:ok,
           %Prepared{
             atmosphere: atm,
             density_at: nil,
             radius: body.equatorial_radius_km,
             mass: mass,
             area: craft.area_m2,
             cd: craft.drag_coefficient,
             rotation: atm.rate,
             capability: cap,
             rotation_product: rotation,
             provider: module
           }}
        end
    end
  end

  defp legacy_density(opts, state, body, mass, craft) do
    with :ok <-
           validate_non_negative(
             :altitude_km,
             Vector3.norm(state.position_km) - body.equatorial_radius_km
           ),
         {:ok, mod, provider_opts, cap} <-
           validate_atmosphere_provider(
             Keyword.get(opts, :atmosphere_provider, @default_atmosphere_provider),
             state,
             body
           ),
         {:ok, rotation} <-
           ConstantEarthRotationProvider.fetch(:earth_rotation,
             seconds_since_j2000: Orbital.Foundation.Epoch.to_seconds(state.epoch)
           ) do
      coverage = cap["coverage"]

      density_at = fn t, altitude ->
        with true <-
               Orbital.Foundation.Arguments.finite_number?(t) and
                 Environment.Provider.time_span_covered?(coverage, t, t),
             {:ok, product} <- fetch_density(mod, provider_opts, altitude),
             {:ok, value} <- density(product, cap) do
          {:ok, value, product}
        else
          false -> {:error, {:unsupported_environment_request, :atmosphere_density}}
          error -> error
        end
      end

      prepared =
        prepared_from_density(
          density_at,
          body.equatorial_radius_km,
          mass,
          craft.area_m2,
          craft.drag_coefficient,
          rotation["earth_rotation_rate_rad_s"],
          cap
        )

      exponential = if mod == ExponentialAtmosphereProvider, do: mod.parameters(cap)
      {:ok, %{prepared | rotation_product: rotation, provider: mod, exponential: exponential}}
    end
  end

  @impl true
  def binding(%{atmosphere: nil, original_opts: opts}), do: opts
  def binding(p), do: {p.atmosphere.description, p.atmosphere.orientation}

  @impl true
  def position_handles(%{atmosphere: nil}), do: []
  def position_handles(%{atmosphere: %{sun: nil}}), do: []
  def position_handles(%{atmosphere: atm}), do: [{atm.epoch.scale, atm.sun}]

  @impl true
  def bind_positions(p, []), do: p
  def bind_positions(p, [slot]), do: put_in(p.atmosphere.sun_slot, slot)

  @impl true
  def known_breaks(%{atmosphere: %{restart: true} = atm}),
    do: &Atmosphere.next_change(atm, &1, &2)

  def known_breaks(_), do: nil

  @impl true
  def orientation_handle(%{atmosphere: nil}), do: nil
  def orientation_handle(p), do: p.atmosphere.orientation

  @impl true
  def bind_orientation(p, slot), do: put_in(p.atmosphere.orientation, slot)

  @impl true
  def validate_span(%{atmosphere: nil}, _, _), do: :ok
  def validate_span(p, a, b), do: Atmosphere.validate_span(p.atmosphere, a, b)

  @impl true
  def acceleration(%{atmosphere: atm} = p, t, r, v, shared) when not is_nil(atm) do
    with {:ok, stage} <- Atmosphere.stage(atm, t, shared),
         rho when is_number(rho) <- atm.driver.density(stage, r),
         :ok <- density_envelope(p, rho) do
      u = Vector3.subtract(v, Vector3.cross(stage.omega, r))
      acceleration_from_density(u, rho, p.area, p.cd, p.mass)
    end
  end

  def acceleration(%{exponential: parameters} = p, _t, r, v, _) when not is_nil(parameters) do
    h = Vector3.norm(r) - p.radius

    with :ok <- validate_non_negative(:altitude_km, h) do
      u = Vector3.subtract(v, Vector3.cross({0.0, 0.0, p.rotation}, r))

      acceleration_from_density(
        u,
        ExponentialAtmosphereProvider.density_at_altitude(h, parameters),
        p.area,
        p.cd,
        p.mass
      )
    end
  rescue
    ArithmeticError -> {:error, {:environment_provider_error, :atmosphere_density_arithmetic}}
  end

  def acceleration(p, t, r, v, _) do
    with {:ok, {_, _, _, _, acceleration, _}} <- terms(p, t, r, v), do: acceleration
  end

  @impl true
  def prepare_partials(%{atmosphere: atm} = p, _) when not is_nil(atm),
    do: {:ok, p, atm.driver.partials_method()}

  def prepare_partials(p, policy) do
    cond do
      function_exported?(p.provider, :density_slope, 1) ->
        {:ok, %{p | slope_method: :analytic}, %{density_slope: :analytic}}

      policy == :central_difference ->
        {:ok, %{p | slope_method: :central_difference}, %{density_slope: :central_difference}}

      true ->
        {:error, {:missing_density_slope, p.provider}}
    end
  end

  @impl true
  def partials(%{atmosphere: atm} = p, t, r, v, shared, params) when not is_nil(atm) do
    with {:ok, stage} <- Atmosphere.stage(atm, t, shared),
         rho when is_number(rho) <- atm.driver.density(stage, r),
         {:ok, gradient} <- atm.driver.density_gradient(stage, r) do
      omega = stage.omega
      u = Vector3.subtract(v, Vector3.cross(omega, r))
      a = acceleration_from_density(u, rho, p.area, p.cd, p.mass)
      drag_partials(p, params, rho, u, a, gradient, omega)
    end
  end

  def partials(p, t, r, v, _, params) do
    with {:ok, {h, rho, _, u, a, product}} <- terms(p, t, r, v),
         {:ok, slope} <- density_slope(p, t, h, product),
         do:
           drag_partials(
             p,
             params,
             rho,
             u,
             a,
             Vector3.scale(r, slope / (h + p.radius)),
             {0, 0, p.rotation}
           )
  end

  defp drag_partials(p, params, rho, u, a, gradient, {wx, wy, wz}) do
    speed = Vector3.norm(u)
    b = -500.0 * p.cd * p.area / p.mass

    dv =
      for i <- 0..2, l <- 0..2 do
        if speed == 0,
          do: 0.0,
          else: b * rho * (if(i == l, do: speed, else: 0.0) + elem(u, i) * elem(u, l) / speed)
      end
      |> List.to_tuple()

    dr =
      for i <- 0..2, l <- 0..2 do
        rotation =
          case l do
            0 -> -wz * elem(dv, 3 * i + 1) + wy * elem(dv, 3 * i + 2)
            1 -> wz * elem(dv, 3 * i) - wx * elem(dv, 3 * i + 2)
            2 -> -wy * elem(dv, 3 * i) + wx * elem(dv, 3 * i + 1)
          end

        rotation + b * speed * elem(u, i) * elem(gradient, l)
      end

    dp =
      for :drag_coefficient <- params,
          do: acceleration_from_density(u, rho, p.area, 1.0, p.mass)

    {a, List.to_tuple(dr), dv, dp}
  end

  defp density_slope(%{slope_method: :analytic, provider: mod}, _, _, product),
    do: {:ok, mod.density_slope(product)}

  defp density_slope(p, t, h, _) do
    step = 6.0e-6 * max(1.0, abs(h))

    with {:ok, plus, _} <- p.density_at.(t, h + step),
         {:ok, minus, _} <- p.density_at.(t, h - step),
         do: {:ok, (plus - minus) / (2 * step)}
  end

  @doc false
  def terms(%{atmosphere: atm} = p, t, r, v) when not is_nil(atm) do
    with {:ok, stage} <- Atmosphere.stage(atm, t, nil),
         {:ok, z, product} <- atm.driver.evaluate(atm.state, stage, r),
         :ok <- density_envelope(p, product.density_kg_m3) do
      air = Vector3.cross(stage.omega, r)
      u = Vector3.subtract(v, air)
      rho = product.density_kg_m3

      evidence =
        Map.merge(product, %{"model" => p.capability["model"], "provenance" => atm.description})

      {:ok, {z, rho, air, u, acceleration_from_density(u, rho, p.area, p.cd, p.mass), evidence}}
    end
  end

  def terms(p, t, r, v) do
    altitude = Vector3.norm(r) - p.radius

    with :ok <- validate_non_negative(:altitude_km, altitude),
         {:ok, density, product} <- p.density_at.(t, altitude) do
      air = Vector3.cross({0.0, 0.0, p.rotation}, r)
      relative = Vector3.subtract(v, air)
      acceleration = acceleration_from_density(relative, density, p.area, p.cd, p.mass)
      {:ok, {altitude, density, air, relative, acceleration, product}}
    end
  end

  defp density_envelope(%{maximum_density: max}, rho)
       when is_number(rho) and rho >= 0 and (is_nil(max) or rho <= max), do: :ok

  defp density_envelope(_, _), do: {:error, {:unsupported_environment_product, :density_kg_m3}}

  @impl true
  def describe(p),
    do: %{
      model: :atmospheric_drag,
      atmosphere: if(p.atmosphere, do: p.atmosphere.description, else: p.capability),
      rotation_rate_rad_s: p.rotation,
      spacecraft_mass_kg: p.mass,
      drag_area_m2: p.area,
      drag_coefficient: p.cd,
      position_only: false,
      estimable_parameters: [:drag_coefficient]
    }

  @doc false
  # Velocity is kilometers per second and the returned acceleration is
  # kilometers per second squared. Density, area, and mass use SI units.
  def acceleration_from_density(
        relative_velocity_km_s,
        density_kg_m3,
        area_m2,
        drag_coefficient,
        mass_kg
      )
      when is_tuple(relative_velocity_km_s) do
    speed_km_s = Vector3.norm(relative_velocity_km_s)

    if speed_km_s == 0.0 or density_kg_m3 == 0.0 do
      {0.0, 0.0, 0.0}
    else
      scale =
        -0.5 * density_kg_m3 * drag_coefficient * area_m2 / mass_kg * speed_km_s * 1_000.0

      Vector3.scale(relative_velocity_km_s, scale)
    end
  end

  defp validate_central_body(%CentralBody{name: :earth, equatorial_radius_km: radius_km})
       when is_number(radius_km) and radius_km > 0.0,
       do: :ok

  defp validate_central_body(%CentralBody{}),
    do: {:error, {:invalid_central_body, :atmospheric_drag}}

  defp validate_state_vector(%StateVector{
         position_km: position_km,
         velocity_km_s: velocity_km_s,
         epoch: epoch
       }) do
    if Vector3.valid?(position_km) and Vector3.valid?(velocity_km_s) and
         Orbital.Foundation.Epoch.valid?(epoch) do
      :ok
    else
      {:error, {:invalid_state, :state_vector}}
    end
  end

  defp validate_state_frame(%StateVector{frame: frame}, central_body) do
    if Frame.compatible_with_central_body?(frame, central_body) and frame.name == :eci_j2000 and
         frame.orientation == :j2000 do
      :ok
    else
      {:error, {:invalid_state, :frame}}
    end
  end

  defp validate_atmosphere_provider(provider, state, central_body) do
    request = %{
      starts_at_s: Orbital.Foundation.Epoch.to_seconds(state.epoch),
      ends_at_s: Orbital.Foundation.Epoch.to_seconds(state.epoch),
      body: central_body.name,
      output: :density_kg_m3
    }

    with {:ok, provider_module, provider_opts} <- provider_parts(provider),
         {:ok, capability} <- Environment.configured_provider_capability(provider),
         :ok <- validate_provider_fetch(provider_module),
         true <- Environment.provider_supports_request?(capability, request) do
      {:ok, provider_module, provider_opts, capability}
    else
      false -> {:error, {:unsupported_environment_request, :atmosphere_density}}
      {:error, _reason} -> {:error, {:invalid_option, :atmosphere_provider}}
    end
  end

  defp provider_parts({provider_module, provider_opts})
       when is_atom(provider_module) and is_list(provider_opts) do
    if Keyword.keyword?(provider_opts),
      do: {:ok, provider_module, provider_opts},
      else: {:error, {:invalid_option, :atmosphere_provider}}
  end

  defp provider_parts(provider_module) when is_atom(provider_module),
    do: {:ok, provider_module, []}

  defp provider_parts(_provider), do: {:error, {:invalid_option, :atmosphere_provider}}

  defp validate_provider_fetch(provider_module) do
    if function_exported?(provider_module, :fetch, 2),
      do: :ok,
      else: {:error, {:invalid_option, :atmosphere_provider}}
  end

  defp fetch_density(provider_module, provider_opts, altitude_km) do
    provider_module.fetch(
      :atmosphere_density,
      Keyword.put(provider_opts, :altitude_km, altitude_km)
    )
  end

  defp density(%{} = product, capability) do
    with :ok <- validate_product_field(product, capability, "provider_id", "id"),
         :ok <- validate_product_field(product, capability, "model", "model") do
      case product["density_kg_m3"] || product[:density_kg_m3] do
        value when is_number(value) and value >= 0.0 -> {:ok, value * 1.0}
        _value -> {:error, {:invalid_environment_product, :density_kg_m3}}
      end
    end
  end

  defp density(_product, _capability),
    do: {:error, {:invalid_environment_product, :density_kg_m3}}

  defp validate_product_field(product, capability, product_field, capability_field) do
    product_atom_field = product_atom_field(product_field)
    product_value = product[product_field] || product[product_atom_field]

    if is_binary(product_value) and product_value == capability[capability_field],
      do: :ok,
      else: {:error, {:invalid_environment_product, product_atom_field}}
  end

  defp product_atom_field("provider_id"), do: :provider_id
  defp product_atom_field("model"), do: :model

  defp validate_options(opts) do
    if Keyword.keyword?(opts),
      do: :ok,
      else: {:error, {:invalid_option, :options}}
  end

  defp spacecraft_mass(%Spacecraft{
         dry_mass_kg: dry_mass_kg,
         propellant_mass_kg: propellant_mass_kg
       })
       when is_number(dry_mass_kg) and dry_mass_kg >= 0.0 and is_number(propellant_mass_kg) and
              propellant_mass_kg >= 0.0,
       do: {:ok, (dry_mass_kg + propellant_mass_kg) * 1.0}

  defp spacecraft_mass(%Spacecraft{}),
    do: {:error, {:invalid_spacecraft, :spacecraft_mass_kg}}

  defp validate_non_negative(_field, value) when is_number(value) and value >= 0.0, do: :ok
  defp validate_non_negative(field, _value), do: {:error, {:invalid_state, field}}

  defp validate_positive(_field, value) when is_number(value) and value > 0.0, do: :ok
  defp validate_positive(field, _value), do: {:error, {:invalid_spacecraft, field}}

  defp validate_spacecraft_non_negative(_field, value)
       when is_number(value) and value >= 0.0,
       do: :ok

  defp validate_spacecraft_non_negative(field, _value),
    do: {:error, {:invalid_spacecraft, field}}
end
