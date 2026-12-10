defmodule Orbital.Link.DownlinkLinkBudget.AtmosphericTerms do
  @moduledoc """
  Budget bridge for a prepared atmospheric result. Place the result under
  `rf_link.atmosphere`, adding `other_losses_db`. Omit the RF explicit-loss
  quantity to derive it, or supply the matching total. Sky coupling requires
  both `noise_excluding_sky_k` and `sky_coupling`; omit the ground terminal's
  temperature to derive it, or supply the matching value.
  """
  alias Orbital.Link.Atmosphere

  @required ~w(frequency_ghz elevation_deg exceedance_percent gas_route editions site_ref coefficients_ref
    rain_branch scintillation_status oxygen_db vapour_db cloud_db gas_db absorbing_db total_db tmr_k tmr_source sky_temperature_k other_losses_db)
  @optional ~w(rain_db scintillation_db noise_excluding_sky_k sky_coupling noise_mode)
  @nonnegative ~w(oxygen_db vapour_db cloud_db other_losses_db)
  @caller "caller_supplied_system_temperature"
  @coupled "coupled_sky_brightness"

  def apply!(%{"rf_link" => %{"atmosphere" => evidence}} = params) when is_map(evidence) do
    {evidence, noise} = verify!(evidence, params)
    total = evidence["other_losses_db"] + evidence["total_db"]

    rf =
      params["rf_link"]
      |> quantity!("explicit_losses", "dB", total)
      |> Map.put("atmosphere", evidence)

    params = Map.put(params, "rf_link", rf)

    if noise do
      Map.update!(
        params,
        "ground_terminal",
        &quantity!(&1, "system_noise_temperature", "K", noise)
      )
    else
      params
    end
  end

  def apply!(%{"rf_link" => %{"atmosphere" => _}}),
    do: raise(ArgumentError, "atmosphere must be an object")

  def apply!(params), do: params

  defp verify!(e, params) do
    check!(
      Map.keys(e) -- (@required ++ @optional) == [] and @required -- Map.keys(e) == [],
      "fields"
    )

    p = e["exceedance_percent"]
    f = e["frequency_ghz"]
    deg = e["elevation_deg"]
    check!(in_range?(p, 0.01, 50) and in_range?(f, 1, 55) and in_range?(deg, 5, 90), "domain")

    hz = get_in(params, ["rf_link", "carrier_frequency", "value"])

    check!(
      is_number(hz) and (hz / 1.0e9 == f or f * 1.0e9 == hz) and
        deg == get_in(params, ["geometry", "elevation", "value"]),
      "geometry or carrier binding"
    )

    check!(
      e["editions"] == Atmosphere.editions() and
        e["gas_route"] in ["at_probability", "attenuation_at_mean_conditions"],
      "model"
    )

    check!(
      reference?(e["site_ref"], "itu.site") and
        reference?(e["coefficients_ref"], "p676.coefficients"),
      "dataset reference"
    )

    check!(Enum.all?(@nonnegative, &nonnegative?(e[&1])), "attenuation")
    rain = component!(e, "rain_db", p <= 5)
    scint = component!(e, "scintillation_db", f >= 4)
    check!(e["rain_branch"] == if(p <= 5, do: "rain", else: "clear_air"), "rain branch")

    check!(
      e["scintillation_status"] == if(f >= 4, do: "modelled", else: "omitted_below_model_range"),
      "scintillation status"
    )

    tmr = e["tmr_k"]

    check!(
      (e["tmr_source"] == "default_275_k" and tmr == 275) or
        (e["tmr_source"] == "surface_temperature" and is_number(tmr) and tmr > 37.34),
      "radiating temperature"
    )

    totals = Atmosphere.totals(e["oxygen_db"], e["vapour_db"], e["cloud_db"], rain, scint, tmr)
    check!(Enum.all?(totals, fn {key, value} -> e[key] == value end), "derived values")
    {mode, noise} = noise!(e)
    check!(Map.get(e, "noise_mode", mode) == mode, "noise mode")
    {Map.put(e, "noise_mode", mode), noise}
  end

  defp noise!(e) do
    case Map.take(e, ~w(noise_excluding_sky_k sky_coupling)) do
      m when map_size(m) == 0 ->
        {@caller, nil}

      %{"noise_excluding_sky_k" => t, "sky_coupling" => c}
      when is_number(t) and t >= 0 and is_number(c) and c > 0 and c <= 1 ->
        {@coupled, t + c * e["sky_temperature_k"]}

      _ ->
        raise ArgumentError, "invalid atmospheric sky coupling"
    end
  end

  defp reference?(ref, kind) when is_binary(ref) do
    case String.split(ref, "@sha256:") do
      [^kind, digest] -> Regex.match?(~r/\A[0-9a-f]{64}\z/, digest)
      _ -> false
    end
  end

  defp reference?(_, _), do: false

  defp component!(e, key, true) do
    check!(nonnegative?(e[key]), key)
    e[key]
  end

  defp component!(e, key, false) do
    check!(not Map.has_key?(e, key), key)
    0
  end

  defp nonnegative?(v), do: is_number(v) and v >= 0
  defp in_range?(v, lo, hi), do: is_number(v) and v >= lo and v <= hi
  defp check!(true, _), do: :ok
  defp check!(false, label), do: raise(ArgumentError, "invalid atmospheric evidence: #{label}")

  defp quantity!(map, key, unit, value) do
    q = %{"unit" => unit, "value" => value}
    check!(Map.get(map, key, q) == q, key)
    Map.put(map, key, q)
  end

  def limits(base, %{"atmosphere" => e}) do
    extra = ["fixed_elevation_annual_atmosphere", "no_polarization_integration", e["noise_mode"]]

    extra =
      if e["scintillation_status"] == "omitted_below_model_range",
        do: ["scintillation_omitted_below_4_ghz" | extra],
        else: extra

    Enum.sort((base -- ["no_atmospheric_rain_or_polarization_integration"]) ++ extra)
  end

  def limits(base, _), do: base
end
