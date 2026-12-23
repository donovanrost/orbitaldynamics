defmodule Orbital.MissionVerification.PlanValidation.Radio do
  @moduledoc "Independent Earth-fixed line of sight and one-way RF closure from recorded inertial samples."
  alias Orbital.Foundation.{Ellipsoid, Vector3, Quaternion, Arguments}
  @rad :math.pi() / 180

  @doc false
  def check!(_, true), do: :ok
  def check!(name, false), do: throw({:contact_check, name})

  def check!(row, q, h, step, mount) do
    p = q["parameters"]
    mode = p["transmission"]
    [clock] = mode["symbol_rates_sps"]
    dir = p["direction"]
    check!("rate", clock > 0 and clock * (1 + mode["roll_off"]) <= h[dir <> "_bandwidth_hz"])
    rate = clock * mode["net_bits_per_symbol"]
    check!("rate", rate > 0 and row["rate_bit_s"] == rate)
    site = q["target"]

    point =
      Ellipsoid.site(
        Ellipsoid.wgs84(),
        site["latitude_deg"],
        site["longitude_deg"],
        site["altitude_km"]
      )

    threshold = mode["threshold"]

    bits =
      case threshold["basis"] do
        "eb_n0" -> threshold["reference_bits_per_symbol"]
        "es_n0" -> 1
      end

    required =
      threshold["value_db"] + mode["implementation_loss_db"] + mode["modulation_loss_db"] +
        p["required_margin_db"] + db(clock * bits)

    peak =
      case dir do
        "receive" ->
          p["terminal_eirp_dbw"] + h["peak_gain_dbi"] - db(h["system_temperature_k"])

        "transmit" ->
          db(h["rf_power_w"]) - h["feeder_loss_db"] + h["peak_gain_dbi"] +
            p["terminal_g_over_t_db_k"]
      end

    # Orthogonal major axes give the worst projection of the two signed ellipses.
    x = h["polarization_ratio"]
    y = p["terminal_polarization_ratio"]
    coupling = (x + y) * (x + y) / ((1 + x * x) * (1 + y * y))
    budget = peak + db(coupling) - p["terminal_pointing_loss_db"] - db(1.380649e-23) - required
    start = row["starts_at_s"]
    stop = row["ends_at_s"]
    check!("sample_epochs", is_integer(step) and step > 0)
    epochs = Enum.to_list(start..(stop - 1)//step) ++ [stop]
    check!("sample_epochs", epochs == Enum.map(row["samples"], & &1["epoch_s"]))

    body = Quaternion.inverse(Quaternion.new!(mount["body_to_payload_quaternion"]))

    axis =
      if h["antenna_boresight_body"],
        do: Arguments.unit!(h["antenna_boresight_body"], "antenna"),
        else: Quaternion.rotate(body, {0, 0, 1})

    margins =
      for s <- row["samples"] do
        {km, elevation, look} = geometry(s, point, axis, body, mount)

        check!(
          "link_geometry",
          elevation >= max(site["minimum_elevation_deg"], p["minimum_elevation_deg"]) - 1.0e-9
        )

        angle = max(0, look - h["steering_limit_deg"])
        check!("link_geometry", angle <= h["maximum_residual_look_angle_deg"] + 1.0e-9)
        floor = h["peak_gain_dbi"] - h["floor_dbi"]

        loss =
          if angle >= 90,
            do: floor,
            else: min(floor, db(2) * log_cos(angle) / log_cos(h["hpbw_deg"] / 2))

        wavelength = 299_792_458 / h[dir <> "_frequency_hz"]
        path = 2 * db(4 * :math.pi() * km * 1000 / wavelength)
        table = Map.get(p, "attenuation_db", [[0, 0], [90, 0]])

        [[l, left], [u, right]] =
          Enum.find(Enum.chunk_every(table, 2, 1, :discard), fn [[_, _], [u, _]] ->
            u >= elevation
          end)

        attenuation = (left * (u - elevation) + right * (elevation - l)) / (u - l)
        margin = budget - loss - path - attenuation
        check!("link_margin", margin >= -1.0e-8 and abs(s["margin_db"] - margin) < 1.0e-7)
        margin
      end

    check!("link_margin", abs(row["min_margin_db"] - Enum.min(margins)) < 1.0e-7)
    rate * (stop - start)
  end

  defp db(x), do: 10 * :math.log10(x)
  defp log_cos(degrees), do: -2 * :math.atanh(:math.pow(:math.tan(degrees * @rad / 2), 2))

  defp geometry(sample, {up, ground}, axis, body, mount) do
    xyz = List.to_tuple(sample["position_km"])
    [i, j, k] = Enum.map(sample["to_fixed"], &List.to_tuple/1)

    check!(
      "link_geometry",
      abs(Vector3.norm(i) - 1) < 1.0e-8 and abs(Vector3.norm(j) - 1) < 1.0e-8 and
        Vector3.norm(Vector3.subtract(Vector3.cross(i, j), k)) < 1.0e-8 and
        abs(Vector3.dot(i, j)) < 1.0e-8
    )

    pos = {Vector3.dot(i, xyz), Vector3.dot(j, xyz), Vector3.dot(k, xyz)}
    check!("link_geometry", Vector3.norm(pos) > 6378.1363)
    line = Vector3.subtract(pos, ground)
    q = Quaternion.new!(sample["quaternion_wxyz"])
    payload = Quaternion.multiply(q, body)
    z = Quaternion.rotate(payload, {0, 0, 1})
    x = Quaternion.rotate(payload, {1, 0, 0})
    roll = List.to_tuple(mount["roll_reference_inertial"])

    check!(
      "link_pointing",
      angle(z, Vector3.scale(xyz, -1)) < 1.0e-7 and
        Vector3.norm(Vector3.cross(z, roll)) > 1.0e-12 and
        angle(Vector3.cross(z, roll), Vector3.cross(z, x)) < 1.0e-7
    )

    boresight = Quaternion.rotate(q, axis)
    fixed = {Vector3.dot(i, boresight), Vector3.dot(j, boresight), Vector3.dot(k, boresight)}
    {Vector3.norm(line), 90 - angle(line, up), angle(fixed, Vector3.scale(line, -1))}
  end

  defp angle(a, b), do: :math.atan2(Vector3.norm(Vector3.cross(a, b)), Vector3.dot(a, b)) / @rad
end
