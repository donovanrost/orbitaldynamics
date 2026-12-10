defmodule Orbital.Link.PassCapacity.Radio do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.Vector3
  alias Orbital.Link.{Antenna, Atmosphere, Polarization, RadioPath, Transmission}
  alias Orbital.Link.Antenna.{Mount, Table}

  @doc "Prepare reusable RF terms. Terminal patterns and atmosphere are preloaded by the caller."
  def prepare(declaration, policy) do
    %{
      spacecraft: tx,
      ground: rx,
      frequency_hz: frequency,
      transmit_power_w: power,
      line_loss_db: loss,
      noise: noise,
      mode: mode,
      allocated_bandwidth_hz: bandwidth
    } = declaration

    profile = Map.get(declaration, :atmosphere)
    policy = Encoding.stringify_keys(policy)
    validate_policy!(policy, profile != nil)

    unless profile == nil or match?(%Atmosphere{}, profile),
      do: raise(ArgumentError, "expected a prepared atmosphere profile")

    frontier = frontier!(mode, bandwidth, policy)

    config = %{
      "spacecraft" => terminal(tx) |> Map.put("spacecraft_id", Map.fetch!(tx, :spacecraft_id)),
      "ground" =>
        terminal(rx) |> Map.put("ground_station_id", Map.fetch!(rx, :ground_station_id)),
      "frequency_hz" => frequency,
      "transmit_power_w" => power,
      "line_loss_db" => loss,
      "noise" => noise_declaration(noise),
      "transmission" => mode,
      "allocated_bandwidth_hz" => bandwidth,
      "policy" => policy,
      "atmosphere" => if(profile, do: Map.merge(profile.evidence, profile.path_inputs))
    }

    config = if profile, do: config, else: Map.delete(config, "atmosphere")
    validate_configuration!(config)

    %{
      tx: tx,
      rx: rx,
      frequency: frequency,
      power_dbw: 10 * :math.log10(power),
      line_loss: loss,
      noise: noise,
      atmosphere: profile,
      frontier: frontier,
      policy: policy,
      config: config
    }
  end

  defp terminal(%{id: id, source: source, pattern: p, polarization: pol}) do
    ensure!(
      text?(id) and text?(source) and is_number(pol) and abs(pol) <= 1,
      "invalid antenna declaration"
    )

    pattern =
      case p do
        %Table{sha256: sha} ->
          %{"type" => "table", "sha256" => sha}

        _ ->
          [kind | args] = Tuple.to_list(p)
          %{"type" => Atom.to_string(kind), "parameters" => args}
      end

    %{"id" => id, "source" => source, "pattern" => pattern, "polarization" => pol}
  end

  @doc "Evaluate one geometry sample. Null polarization and the elevation mask have explicit states."
  def sample(p, %{range_km: range, elevation_deg: el} = g) do
    ensure!(
      positive?(range) and is_number(el) and el >= -90 and el <= 90,
      "invalid range or elevation"
    )

    if el < p.policy["minimum_elevation_deg"] do
      :masked
    else
      %{los: los, spacecraft_axes: tx, ground_axes: rx} = g
      ensure!(abs(Vector3.dot(los, los) - 1) < 1.0e-9, "line of sight must be a unit vector")

      tilt =
        case g do
          %{relative_tilt_deg: angle, tilt_source: source}
          when is_number(angle) and is_binary(source) and source != "" ->
            angle

          g when is_map_key(g, :relative_tilt_deg) or is_map_key(g, :tilt_source) ->
            raise ArgumentError, "relative tilt requires a numeric angle and source"

          _ ->
            case Polarization.relative_tilt(
                   {p.tx.polarization, elem(tx, 0)},
                   {p.rx.polarization, elem(rx, 0)},
                   los
                 ) do
              {:ok, angle} -> angle
              {:error, reason} -> raise ArgumentError, "undefined polarization tilt: #{reason}"
            end
        end

      plf = Polarization.plf(p.tx.polarization, p.rx.polarization, tilt)

      if plf == 0 do
        :polarization_null
      else
        tx_gain = Antenna.gain_dbi(p.tx.pattern, Mount.direction(tx, los))
        rx_gain = Antenna.gain_dbi(p.rx.pattern, Mount.direction(rx, Vector3.scale(los, -1)))
        {loss, sky} = atmospheric_terms(p.atmosphere, el)

        noise =
          case p.noise do
            {:fixed, k} -> k
            {:sky, k, coupling} -> k + coupling * sky
          end

        path = RadioPath.free_space_loss_db(range * 1000.0, p.frequency)

        received =
          RadioPath.received_power_dbw(
            p.power_dbw + tx_gain,
            rx_gain,
            path,
            p.line_loss + loss + Polarization.loss_db(plf)
          )

        {:ok, received - RadioPath.noise_density_dbw_hz(noise)}
      end
    end
  end

  defp atmospheric_terms(nil, _el), do: {0.0, 0.0}

  defp atmospheric_terms(profile, el) do
    {:ok, values} = Atmosphere.evaluate(profile, el)
    {values["total_db"], values["sky_temperature_k"]}
  end

  def validate_policy!(p, atmosphere?) do
    ensure!(map_size(p) == 4, "unknown or missing policy field")
    min_el = p["minimum_elevation_deg"]

    ensure!(
      is_number(min_el) and min_el >= if(atmosphere?, do: 5, else: 0) and min_el <= 90 and
        nonnegative?(p["acquisition_s"]) and text?(p["acquisition_source"]),
      "invalid mask or acquisition policy"
    )
  end

  def frontier!(mode, bandwidth, policy) do
    case Transmission.prepare(mode, bandwidth, policy["required_margin_db"]) do
      {:ok, frontier} -> frontier
      {:error, reason} -> raise ArgumentError, "invalid transmission: #{inspect(reason)}"
    end
  end

  defp noise_declaration({:fixed, k}), do: %{"system_temperature_k" => k}

  defp noise_declaration({:sky, k, coupling}),
    do: %{"noise_excluding_sky_k" => k, "sky_coupling" => coupling}

  defp noise_declaration(_), do: raise(ArgumentError, "unknown noise route")

  def validate_configuration!(c) do
    ensure!(
      positive?(c["frequency_hz"]) and positive?(c["transmit_power_w"]) and
        nonnegative?(c["line_loss_db"]),
      "invalid radio path"
    )

    for terminal <- [c["spacecraft"], c["ground"]] do
      ensure!(
        text?(terminal["id"]) and text?(terminal["source"]) and
          is_number(terminal["polarization"]) and abs(terminal["polarization"]) <= 1,
        "invalid terminal"
      )

      valid =
        case terminal["pattern"] do
          %{"type" => "table", "sha256" => sha} ->
            is_binary(sha) and Regex.match?(~r/^[0-9a-f]{64}\z/, sha)

          %{"type" => "isotropic", "parameters" => [peak]} ->
            is_number(peak)

          %{"type" => kind, "parameters" => [peak, scale, floor]}
          when kind in ["cosine", "gaussian"] ->
            is_number(peak) and positive?(scale) and is_number(floor) and floor <= peak

          _ ->
            false
        end

      ensure!(valid, "invalid gain pattern")
    end

    atmo = c["atmosphere"]

    if atmo do
      ensure!(
        is_number(atmo["frequency_ghz"]) and
          abs(atmo["frequency_ghz"] * 1.0e9 - c["frequency_hz"]) <= 1.0e-12 * c["frequency_hz"] and
          is_number(atmo["exceedance_percent"]) and atmo["exceedance_percent"] >= 0.01 and
          atmo["exceedance_percent"] <= 50 and dataset_ref?(atmo["site_ref"]) and
          dataset_ref?(atmo["coefficients_ref"]),
        "invalid atmosphere reference"
      )
    end

    case c["noise"] do
      %{"system_temperature_k" => k} = noise when map_size(noise) == 1 ->
        ensure!(positive?(k), "invalid fixed noise")

      %{"noise_excluding_sky_k" => k, "sky_coupling" => coupling} = noise
      when map_size(noise) == 2 ->
        ensure!(
          atmo != nil and positive?(k) and is_number(coupling) and coupling >= 0 and coupling <= 1,
          "invalid sky noise"
        )

      _ ->
        raise ArgumentError, "unknown noise route"
    end
  end

  defp dataset_ref?(ref), do: is_binary(ref) and Regex.match?(~r/^.+@sha256:[0-9a-f]{64}\z/, ref)

  defp ensure!(true, _), do: :ok
  defp ensure!(false, message), do: raise(ArgumentError, message)
  defp positive?(v), do: is_number(v) and v > 0
  defp nonnegative?(v), do: is_number(v) and v >= 0
  defp text?(v), do: is_binary(v) and String.trim(v) != ""
end
