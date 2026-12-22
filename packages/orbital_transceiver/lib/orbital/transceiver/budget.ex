defmodule Orbital.Transceiver.Budget do
  @moduledoc "Fixed-clock one-way budget with uncontrolled relative polarization tilt."
  alias Orbital.Link.{Antenna, Polarization, RadioPath, Transmission}
  alias Orbital.MissionAnalysis.Support

  def clock!(p, hardware) do
    direction = p["direction"]
    unless direction in ~w(receive transmit), do: raise(ArgumentError, "invalid direction")
    mode = p["transmission"]

    unless is_map(mode) and match?([_], mode["symbol_rates_sps"]),
      do: raise(ArgumentError, "one symbol clock required")

    bandwidth = hardware[direction <> "_bandwidth_hz"]

    case Transmission.prepare(mode, bandwidth, p["required_margin_db"]) do
      {:ok, frontier} ->
        row = Transmission.row(frontier, 0)

        if row.information_rate_bps > 1.0e15,
          do: raise(ArgumentError, "information rate exceeds recorder domain")

        row

      {:error, reason} ->
        raise ArgumentError, "invalid transmission: #{inspect(reason)}"
    end
  end

  def prepare(p, h, mask) do
    clock = clock!(p, h)
    direction = p["direction"]
    p = Map.put_new(p, "attenuation_db", [[0, 0], [90, 0]])

    extra =
      if direction == "receive",
        do: ["terminal_eirp_dbw"],
        else: ~w(terminal_g_over_t_db_k from_storage)

    Support.fields!(
      p,
      ~w(direction transmission required_margin_db minimum_elevation_deg terminal_pointing_loss_db terminal_polarization_ratio attenuation_db) ++
        extra,
      "radio request"
    )

    {eirp, gt} =
      case direction do
        "receive" ->
          {Support.number!(p, "terminal_eirp_dbw", -300, 300),
           h["peak_gain_dbi"] - 10 * :math.log10(h["system_temperature_k"])}

        "transmit" ->
          unless is_boolean(p["from_storage"]),
            do: raise(ArgumentError, "from_storage must be boolean")

          {10 * :math.log10(h["rf_power_w"]) - h["feeder_loss_db"] + h["peak_gain_dbi"],
           Support.number!(p, "terminal_g_over_t_db_k", -300, 300)}
      end

    frequency = h[direction <> "_frequency_hz"]

    {_, coupling} =
      Polarization.plf_bounds(
        h["polarization_ratio"],
        Support.number!(p, "terminal_polarization_ratio", -1, 1)
      )

    terminal_loss = Support.number!(p, "terminal_pointing_loss_db", 0, 300)
    table = table!(p["attenuation_db"], mask)
    [_, best] = List.last(table)
    path = RadioPath.free_space_loss_db(1000, frequency)

    cn0 =
      if coupling > 0,
        do:
          eirp + gt - terminal_loss - Polarization.loss_db(coupling) -
            RadioPath.noise_density_dbw_hz(1) - path

    closure = clock.closure_c_n0_db_hz

    %{
      direction: direction,
      rate: clock.information_rate_bps,
      coupling: coupling,
      table: table,
      peak_cn0: cn0,
      closure: closure,
      eirp: eirp,
      gt: gt,
      frequency: frequency,
      max_range: if(cn0, do: range_bound((cn0 - closure - best) / 20))
    }
  end

  # Extreme Eb/N0 reference scales can exceed the floating-point range.
  # In that case skip range rejection, retaining the geometric bounds.
  defp range_bound(log_km) when log_km > 308, do: :unbounded
  defp range_bound(log_km), do: :math.pow(10, log_km)

  defp table!(rows, mask) when is_list(rows) and length(rows) in 2..181 do
    {last, _} =
      Enum.reduce(rows, {-1, 300}, fn
        [e, a], {prev, loss}
        when is_number(e) and is_number(a) and e >= 0 and e > prev and e <= 90 and a >= 0 and
               a <= loss ->
          {e, a}

        _, _ ->
          raise ArgumentError, "invalid attenuation grid"
      end)

    if hd(hd(rows)) > mask or last != 90,
      do: raise(ArgumentError, "attenuation must cover mask to zenith")

    rows
  end

  defp table!(_, _), do: raise(ArgumentError, "expected 2 to 181 attenuation rows")

  defp loss([[x, y] | _], e) when e <= x, do: y
  defp loss([[x, y], [u, v] | _], e) when e <= u, do: y + (v - y) * ((e - x) / (u - x))
  defp loss([_ | [_ | _] = rest], e), do: loss(rest, e)
  defp loss([[_, y]], _), do: y

  def sample(s, geometry, angle) do
    pointing = Antenna.pointing_loss_db(s.pattern, angle)
    attenuation = loss(s.table, geometry.elevation_deg)

    cn0 =
      if s.peak_cn0,
        do: s.peak_cn0 - 20 * :math.log10(geometry.slant_range_km) - pointing - attenuation

    margin = if cn0, do: cn0 - s.closure

    {margin,
     %{
       "c_n0_db_hz" => cn0,
       "link_margin_db" => margin,
       "closure_c_n0_db_hz" => s.closure,
       "spacecraft_pointing_loss_db" => pointing,
       "attenuation_db" => attenuation,
       "information_rate_bit_s" => s.rate,
       "peak_eirp_dbw" => s.eirp,
       "peak_g_over_t_db_k" => s.gt,
       "frequency_hz" => s.frequency,
       "residual_look_angle_deg" => angle
     }}
  end
end
