defmodule Orbital.Link.Atmosphere do
  @moduledoc """
  Annual Earth-space attenuation statistics for a fixed elevation. The result is
  exceeded for `p` percent of an average year at that elevation. Evaluating successive
  samples describes the dependence on geometry. Pass availability requires weighting
  by time at elevation (ITU-R P.618-14 §8).

  Load a snapshot with `Site.parse/1` or extract a site with `Climatology.site/4`.
  Load P.676 tables with `Coefficients.parse/3`.
  Prepare once per site, link and exceedance percentage, then evaluate in the pass loop.
  """
  alias Orbital.Artifact.Dataset
  alias Orbital.Link.Atmosphere.{Site, Coefficients, Gas, Rain, Troposphere}
  defstruct [:gas, :cloud, :rain, :scint, :evidence, :path_inputs]
  @editions ~w(P.618-14 P.676-13 P.838-3 P.839-4 P.453-14 P.840-9)
  def editions, do: @editions

  def prepare(
        %Site{} = site,
        %{
          frequency_ghz: f,
          polarization: polarization,
          antenna_diameter_m: d,
          antenna_efficiency: eta
        } = link,
        p,
        %Coefficients{} = tables
      ) do
    mode = Map.get(link, :scintillation, :modelled)

    with :ok <- domain(f, p, mode),
         true <- is_number(d) and d > 0 and is_number(eta) and eta > 0 and eta <= 1,
         {:ok, tilt} <- tilt(polarization),
         :ok <- probabilities(site, max(5, p)),
         {:ok, gas} <- Gas.zenith(f, site.mean, site.surface, site.column, tables),
         {:ok, kl} <- Troposphere.liquid_coefficient(f),
         {:ok, rain} <- rain(site, f, tilt, p),
         {:ok, scint} <- scintillation(mode, f, site.nwet, d, eta, p) do
      evidence = %{
        "frequency_ghz" => f,
        "exceedance_percent" => p,
        "editions" => @editions,
        "site_ref" => Dataset.ref(site.dataset),
        "coefficients_ref" => Dataset.ref(tables.dataset),
        "rain_branch" => if(p <= 5, do: "rain", else: "clear_air"),
        "scintillation_status" =>
          if(mode == :omitted, do: "omitted_below_model_range", else: "modelled"),
        "gas_route" =>
          if(site.gas_route == "mean",
            do: "attenuation_at_mean_conditions",
            else: "at_probability"
          ),
        "tmr_k" => site.tmr,
        "tmr_source" => site.tmr_source
      }

      {:ok,
       %__MODULE__{
         gas: gas,
         cloud: kl * site.liquid,
         rain: rain,
         scint: scint,
         path_inputs: %{
           "antenna_diameter_m" => d,
           "antenna_efficiency" => eta,
           "rain_polarization_tilt_deg" => tilt
         },
         evidence: evidence
       }}
    else
      false -> {:error, :invalid_antenna}
      error -> error
    end
  rescue
    ArithmeticError -> {:error, :invalid_atmospheric_inputs}
  end

  def prepare(_, _, _, _), do: {:error, :invalid_atmospheric_inputs}

  defp domain(f, _, _) when not is_number(f) or f < 1 or f > 55,
    do: {:error, :frequency_out_of_range}

  defp domain(_, p, _) when not is_number(p) or p < 0.01 or p > 50,
    do: {:error, :probability_out_of_range}

  defp domain(f, _, :omitted) when f < 4, do: :ok
  defp domain(f, _, :modelled) when f >= 4, do: :ok
  defp domain(_, _, _), do: {:error, :invalid_scintillation_mode}
  defp tilt(:circular), do: {:ok, 45}
  defp tilt({:linear, deg}) when is_number(deg), do: {:ok, deg}
  defp tilt(_), do: {:error, :invalid_polarization}

  defp probabilities(site, p) do
    if site.cloud_percent == p and (site.gas_percent == nil or site.gas_percent == p),
      do: :ok,
      else: {:error, :probability_mismatch}
  end

  defp rain(_, _, _, p) when p > 5, do: {:ok, nil}

  defp rain(site, f, tilt, p),
    do: Rain.prepare(f, tilt, site.latitude, site.height_difference, site.rain_rate, p)

  defp scintillation(:omitted, _, _, _, _, _), do: {:ok, nil}
  defp scintillation(:modelled, f, n, d, e, p), do: Troposphere.scintillation(f, n, d, e, p)

  def evaluate(%__MODULE__{} = profile, deg) when is_number(deg) and deg >= 5 and deg <= 90 do
    rad = deg * (:math.pi() / 180)
    s = :math.sin(rad)
    oxygen = profile.gas.oxygen_db / s
    vapour = profile.gas.vapour_db / s
    cloud = profile.cloud / s
    rain = if profile.rain, do: Rain.path(profile.rain, deg, s, :math.cos(rad)).loss_db
    scint = if profile.scint, do: Troposphere.scintillation_path(profile.scint, s).loss_db

    result =
      Map.merge(profile.evidence, %{
        "elevation_deg" => deg,
        "oxygen_db" => oxygen,
        "vapour_db" => vapour,
        "cloud_db" => cloud
      })

    result = if rain, do: Map.put(result, "rain_db", rain), else: result
    result = if scint, do: Map.put(result, "scintillation_db", scint), else: result

    {:ok,
     Map.merge(result, totals(oxygen, vapour, cloud, rain || 0, scint || 0, result["tmr_k"]))}
  rescue
    ArithmeticError -> {:error, :invalid_atmospheric_inputs}
  end

  def evaluate(_, _), do: {:error, :elevation_out_of_range}

  @doc false
  def totals(oxygen, vapour, cloud, rain, scint, tmr) do
    gas = oxygen + vapour
    absorbing = gas + cloud + rain
    transmittance = 10 ** (-absorbing / 10)

    %{
      "gas_db" => gas,
      "absorbing_db" => absorbing,
      "total_db" => gas + :math.sqrt((cloud + rain) ** 2 + scint ** 2),
      "sky_temperature_k" => tmr * (1 - transmittance) + 2.7 * transmittance
    }
  end
end
