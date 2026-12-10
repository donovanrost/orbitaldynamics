defmodule Orbital.Link.PassCapacity do
  @moduledoc """
  Potential net information bits for one fixed-clock downlink over a bound contact.
  Geometry samples use right-handed antenna triads in one common frame. See the
  package README for declaration, sampling and replay conventions.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.Link.{DownlinkLinkBudget, Transmission}
  alias Orbital.Link.PassCapacity.{Radio, Solver}

  @binding_fields ~w(id contact_id spacecraft_id ground_station_id direction mode starts_at_s ends_at_s source_window source_window_id source_window_revision)
  @binding_keys @binding_fields ++ Enum.map(@binding_fields, &String.to_atom/1)
  @model "fixed_clock_max_supported_bits"
  @contract "downlink_pass_capacity.v1"
  @assumptions [
    "same_sign_excursions_between_grid_samples_can_be_missed",
    "piecewise_linear_elevation_dwell_geometry_weighting_only",
    "design_exceedance_is_per_elevation_not_joint_pass_confidence",
    "supported_bits_are_potential_net_information"
  ]

  @doc "Prepare reusable RF terms from loaded terminals, optional atmosphere and fixed-clock policy."
  defdelegate prepare(declaration, policy), to: Radio

  @doc "Evaluate C/N0 at one geometry sample, including elevation mask and polarization nulls."
  defdelegate sample(prepared, geometry), to: Radio

  @doc "Bind a sampled pass to its exact contact interval and geometry provenance."
  def build(contact, prepared, geometry, source, controls) do
    binding = binding!(contact)
    validate_owners!(prepared.config, binding)
    source = Encoding.stringify_keys(source)

    ensure!(
      Enum.all?(~w(state station attitude), &text?(source[&1])),
      "missing geometry identities"
    )

    controls = Encoding.stringify_keys(controls)
    controls!(controls, binding)

    sampler = fn t ->
      g = geometry.(t)

      cn0 =
        case sample(prepared, g) do
          {:ok, value} -> value
          _ -> nil
        end

      {g.elevation_deg, cn0}
    end

    result = Solver.integrate(sampler, prepared.frontier, binding, prepared.policy, controls)

    core =
      Map.merge(result, %{
        "schema_contract" => @contract,
        "model" => @model,
        "contact_binding" => binding,
        "geometry_source" => source,
        "configuration" => prepared.config,
        "controls" => controls,
        "assumptions" => @assumptions
      })

    Map.put(core, "id", artifact_id(core))
  end

  defp binding!(contact) do
    c = contact |> Map.take(@binding_keys) |> Encoding.stringify_keys()
    b = DownlinkLinkBudget.normalize_contact_binding!(c)

    ensure!(
      b["direction"] == "downlink" and b["mode"] == "fixed_single_carrier",
      "invalid contact mode"
    )

    if is_map(c["source_window"]) do
      for {key, bkey} <- [
            {"id", "source_window_id"},
            {"revision", "source_window_revision"},
            {"ground_station_id", "ground_station_id"},
            {"spacecraft_id", "spacecraft_id"}
          ],
          Map.has_key?(c["source_window"], key),
          do: ensure!(c["source_window"][key] == b[bkey], "source window mismatch")

      w = c["source_window"]

      ensure!(
        (w["starts_at_s"] == nil or
           (is_number(w["starts_at_s"]) and w["starts_at_s"] <= b["starts_at_s"])) and
          (w["ends_at_s"] == nil or
             (is_number(w["ends_at_s"]) and w["ends_at_s"] >= b["ends_at_s"])),
        "contact outside source window"
      )
    end

    b
  end

  defp controls!(c, b) do
    ensure!(
      positive?(c["max_step_s"]) and positive?(c["time_tolerance_s"]) and
        c["time_tolerance_s"] <= c["max_step_s"],
      "invalid sampling controls"
    )

    ensure!(b["starts_at_s"] + c["max_step_s"] > b["starts_at_s"], "step below time precision")
  end

  @doc "Check evidence arithmetic and identity without resampling the ephemeris."
  def validate_artifact(a) do
    case Orbital.Link.PassCapacity.Spec.issues(a) do
      [] -> :ok
      [issue | _] -> {:error, "#{issue["path"]}: #{issue["message"]}"}
    end
  rescue
    e in [ArgumentError, Protocol.UndefinedError] -> {:error, Exception.message(e)}
  end

  @doc false
  def check_evidence(a) do
    ensure!(
      a["schema_contract"] == @contract and a["model"] == @model and
        a["assumptions"] == @assumptions,
      "invalid capacity model"
    )

    b = a["contact_binding"]
    ensure!(binding!(b) == b, "invalid contact binding")
    controls!(a["controls"], b)
    c = a["configuration"]
    Radio.validate_configuration!(c)
    validate_owners!(c, b)
    validate_margins!(a["observed_margin_db"], b, a["supported_bits"])

    ensure!(
      Enum.all?(~w(state station attitude), &text?(a["geometry_source"][&1])),
      "missing geometry identities"
    )

    policy = c["policy"]
    Radio.validate_policy!(policy, c["atmosphere"] != nil)
    f = Radio.frontier!(c["transmission"], c["allocated_bandwidth_hz"], policy)

    index =
      Enum.find(0..(tuple_size(f.rows) - 1), fn i ->
        Transmission.row(f, i).symbol_rate_sps == a["symbol_rate_sps"]
      end)

    ensure!(index != nil, "invalid clock")
    row = Transmission.row(f, index)

    Enum.reduce(a["segments"], b["starts_at_s"], fn s, last ->
      ensure!(
        is_number(s["closure_start_s"]) and s["closure_start_s"] >= last and
          s["starts_at_s"] == s["closure_start_s"] + policy["acquisition_s"] and
          is_number(s["ends_at_s"]) and
          s["ends_at_s"] > s["starts_at_s"] and s["ends_at_s"] <= b["ends_at_s"] and
          s["symbol_rate_sps"] == row.symbol_rate_sps and
          s["information_rate_bps"] == row.information_rate_bps,
        "invalid capacity segment"
      )

      s["ends_at_s"]
    end)

    bits = Solver.supported_bits(a["segments"])

    ensure!(
      a["supported_bits"] == bits and
        a["status"] == if(bits > 0, do: "supported", else: "no_usable_interval"),
      "invalid supported bits"
    )

    dwell = a["elevation_dwell_s"]

    ensure!(
      length(dwell) == 18 and Enum.all?(dwell, &nonnegative?/1) and
        Enum.sum(dwell) <= b["duration_s"] * (1 + 1.0e-10),
      "invalid elevation dwell"
    )

    ensure!(
      is_integer(a["evaluation_count"]) and a["evaluation_count"] >= 2,
      "invalid evaluation count"
    )

    ensure!(a["id"] == artifact_id(Map.delete(a, "id")), "invalid capacity identity")
    :ok
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp validate_owners!(c, b) do
    ensure!(
      c["spacecraft"]["spacecraft_id"] == b["spacecraft_id"] and
        c["ground"]["ground_station_id"] == b["ground_station_id"],
      "terminal owner mismatch"
    )
  end

  defp validate_margins!(m, b, bits) do
    if m == %{} do
      ensure!(bits == 0, "missing observed margins")
    else
      ensure!(
        is_number(m["minimum_db"]) and is_number(m["maximum_db"]) and
          m["minimum_db"] <= m["maximum_db"] and (bits == 0 or m["maximum_db"] >= 0),
        "invalid observed extrema"
      )

      for key <- ~w(minimum_at_s maximum_at_s),
          do:
            ensure!(
              is_number(m[key]) and m[key] >= b["starts_at_s"] and m[key] <= b["ends_at_s"],
              "invalid margin epoch"
            )
    end
  end

  defp artifact_id(core), do: "downlink_pass_capacity:" <> Encoding.content_digest(core)

  def replay(artifact, prepared, geometry) do
    rebuilt =
      build(
        artifact["contact_binding"],
        prepared,
        geometry,
        artifact["geometry_source"],
        artifact["controls"]
      )

    if rebuilt == artifact, do: :ok, else: {:error, :replay_mismatch}
  end

  def evidence_for_contact(c)
      when is_map_key(c, "downlink_pass_capacity") or is_map_key(c, :downlink_pass_capacity) do
    a =
      Encoding.stringify_keys(
        Map.get(c, "downlink_pass_capacity", Map.get(c, :downlink_pass_capacity))
      )

    case validate_artifact(a) do
      :ok ->
        validate_binding!(c, a)

      {:error, reason} ->
        raise ArgumentError, "invalid pass capacity: #{reason}"
    end

    a
  end

  def evidence_for_contact(_), do: nil

  @doc false
  def validate_binding!(contact, validated_pass) do
    ensure!(binding!(contact) == validated_pass["contact_binding"], "stale pass capacity binding")
  end

  @doc "Convert allocated contacts to recorder intervals in the same seconds origin."
  def recorder_rows(allocated_contacts) do
    ensure!(
      Enum.uniq_by(allocated_contacts, & &1["spacecraft_id"]) |> length() <= 1,
      "recorder allocations must belong to one spacecraft"
    )

    rows =
      Enum.flat_map(allocated_contacts, fn c ->
        ensure!(
          c["effective_allocation_status"] == "allocated",
          "recorder requires an effective allocation"
        )

        c =
          if Map.has_key?(c, "contact_id"),
            do: Map.put(c, "id", c["contact_id"]),
            else: c

        a = evidence_for_contact(c) || raise ArgumentError, "missing pass capacity"

        for s <- a["segments"] do
          ensure!(s["information_rate_bps"] <= 1.0e15, "recorder rate out of range")

          %{
            "contact_id" => a["contact_binding"]["contact_id"],
            "starts_at_s" => s["starts_at_s"],
            "ends_at_s" => s["ends_at_s"],
            "rate_bit_s" => s["information_rate_bps"],
            "efficiency" => 1.0,
            "source" => a["id"]
          }
        end
      end)
      |> Enum.sort_by(& &1["starts_at_s"])

    ensure!(length(rows) <= 512, "too many recorder rows")

    Enum.reduce(rows, nil, fn row, last ->
      ensure!(last == nil or row["starts_at_s"] >= last, "overlapping recorder allocations")
      row["ends_at_s"]
    end)

    rows
  end

  @doc "ITU-R P.618 §8 time-weighted exceedance (%) for one impairment level across elevation bins."
  def weighted_exceedance_percent(dwell, percentages) do
    ensure!(
      length(dwell) == length(percentages) and Enum.all?(dwell, &nonnegative?/1) and
        Enum.all?(percentages, &(is_number(&1) and &1 >= 0 and &1 <= 100)) and Enum.sum(dwell) > 0,
      "invalid elevation-bin statistics"
    )

    Enum.zip_with(dwell, percentages, &*/2) |> Enum.sum() |> Kernel./(Enum.sum(dwell))
  end

  defp ensure!(true, _), do: :ok
  defp ensure!(false, message), do: raise(ArgumentError, message)
  defp positive?(v), do: is_number(v) and v > 0
  defp nonnegative?(v), do: is_number(v) and v >= 0
  defp text?(v), do: is_binary(v) and String.trim(v) != ""
end
