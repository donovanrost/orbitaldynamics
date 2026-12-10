defmodule Orbital.Link.Transmission do
  @moduledoc """
  Information rate for one sourced modulation/coding scheme with selectable symbol rates.

  Supply a string-keyed mode as shown in the package README. Net bits per transmitted
  symbol include all framing overhead. An Eb/N0 threshold additionally declares the
  bit definition of its source through reference bits per symbol. Both losses are in dB.
  A prepared frontier can be reused for many C/N0 samples at one allocation and policy.
  """

  @fields ~w(id source net_bits_per_symbol roll_off threshold implementation_loss_db modulation_loss_db symbol_rates_sps)
  @finite 1.7976931348623157e308
  defstruct [:rows, :required_es_n0_db]

  @doc """
  Return `{:ok, prepared}` with eligible rates in ascending order or `{:error, reason}`.
  Field errors identify the invalid field. Duplicate clocks and an empty allocation
  have distinct reasons.
  """
  def prepare(mode, allocated_hz, margin_db) do
    fields!(mode, @fields, "transmission")

    unless is_binary(mode["id"]) and Regex.match?(~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*\z/, mode["id"]),
      do: invalid(:invalid_id)

    unless is_binary(mode["source"]) and String.trim(mode["source"]) != "",
      do: invalid(:invalid_source)

    positive!(allocated_hz, :invalid_allocated_bandwidth)
    bounded!(margin_db, 0, 100, :invalid_required_margin_db)
    eta = positive!(mode["net_bits_per_symbol"], :invalid_net_bits_per_symbol)
    alpha = bounded!(mode["roll_off"], 0, 1, :invalid_roll_off)
    required = required_es!(mode["threshold"])

    implementation =
      bounded!(mode["implementation_loss_db"], 0, 300, :invalid_implementation_loss_db)

    modulation = bounded!(mode["modulation_loss_db"], 0, 300, :invalid_modulation_loss_db)
    base = required + implementation + modulation + margin_db
    rates = mode["symbol_rates_sps"]

    unless is_list(rates) and rates != [],
      do: invalid(:invalid_symbol_rates)

    rates = rates |> Enum.map(&positive!(&1, :invalid_symbol_rate)) |> Enum.sort()
    if Enum.dedup(rates) != rates, do: invalid(:duplicate_symbol_rate)

    # Discard out-of-band clocks before multiplying: a finite clock times (1 + α) can overflow.
    rows =
      for rs <- rates,
          rs <= allocated_hz,
          occupied = rs * (1 + alpha),
          occupied <= allocated_hz do
        log_rs = 10 * :math.log10(rs)
        info = positive!(rs * eta, :invalid_information_rate)
        {base + log_rs, rs, info, occupied, log_rs}
      end

    if rows == [], do: invalid(:no_rate_fits_allocation)
    {:ok, %__MODULE__{rows: List.to_tuple(rows), required_es_n0_db: required}}
  rescue
    ArithmeticError -> {:error, :nonfinite_arithmetic}
  catch
    {:invalid_transmission, reason} -> {:error, reason}
  end

  @doc """
  Return {zero-based row index, remaining policy margin in dB}. Below all thresholds,
  return {:below_threshold, negative margin} relative to the slowest eligible row.
  Use `row/2` to inspect the operating point at an index.
  """
  def evaluate(%__MODULE__{rows: rows}, cn0) do
    index = search(rows, cn0, 0, tuple_size(rows)) - 1

    if index < 0 do
      {:below_threshold, cn0 - elem(elem(rows, 0), 0)}
    else
      {index, cn0 - elem(elem(rows, index), 0)}
    end
  end

  @doc "Inspect an eligible operating point. Index zero is the slowest eligible clock."
  def row(%__MODULE__{rows: rows, required_es_n0_db: required}, index) do
    {closure, rs, rate, occupied, log_rs} = elem(rows, index)

    %{
      closure_c_n0_db_hz: closure,
      symbol_rate_sps: rs,
      information_rate_bps: rate,
      occupied_bandwidth_hz: occupied,
      log_symbol_rate_db: log_rs,
      required_es_n0_db: required
    }
  end

  defp search(_rows, _cn0, lo, lo), do: lo

  defp search(rows, cn0, lo, hi) do
    mid = div(lo + hi, 2)

    if elem(elem(rows, mid), 0) <= cn0,
      do: search(rows, cn0, mid + 1, hi),
      else: search(rows, cn0, lo, mid)
  end

  defp required_es!(%{"basis" => basis} = threshold) when basis in ["eb_n0", "es_n0"] do
    if basis == "eb_n0" and not Map.has_key?(threshold, "reference_bits_per_symbol"),
      do: invalid(:missing_reference_bits_per_symbol)

    keys = ~w(basis value_db target)

    fields!(
      threshold,
      if(basis == "eb_n0", do: ["reference_bits_per_symbol" | keys], else: keys),
      "threshold"
    )

    target = threshold["target"]
    fields!(target, ~w(metric probability), "target")
    unless target["metric"] in ~w(ber fer per), do: invalid(:invalid_target_metric)
    probability = positive!(target["probability"], :invalid_target_probability)
    if probability >= 1, do: invalid(:invalid_target_probability)
    value = bounded!(threshold["value_db"], -300, 300, :invalid_threshold_value_db)

    case basis do
      "es_n0" ->
        value

      "eb_n0" ->
        reference =
          positive!(threshold["reference_bits_per_symbol"], :invalid_reference_bits_per_symbol)

        value + 10 * :math.log10(reference)
    end
  end

  defp required_es!(_), do: invalid(:invalid_threshold_basis)

  defp fields!(map, keys, scope) do
    unless is_map(map) and map_size(map) == length(keys) and
             Enum.all?(keys, &Map.has_key?(map, &1)),
           do: invalid({:invalid_fields, scope})
  end

  defp positive!(v, _) when is_number(v) and v > 0 and v <= @finite, do: v / 1
  defp positive!(_, reason), do: invalid(reason)
  defp bounded!(v, lo, hi, _) when is_number(v) and v >= lo and v <= hi, do: v
  defp bounded!(_, _lo, _hi, reason), do: invalid(reason)

  defp invalid(reason), do: throw({:invalid_transmission, reason})
end
