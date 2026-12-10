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

  @doc "Prepare the eligible rates in ascending order, raising ArgumentError for an invalid declaration."
  def prepare(mode, allocated_hz, margin_db) do
    fields!(mode, @fields, "transmission")

    unless is_binary(mode["id"]) and Regex.match?(~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*\z/, mode["id"]),
      do: raise(ArgumentError, "transmission.id must be a stable ID")

    unless is_binary(mode["source"]) and String.trim(mode["source"]) != "",
      do: raise(ArgumentError, "transmission.source must identify the document and locator")

    positive!(allocated_hz, "allocated_bandwidth")
    bounded!(margin_db, 0, 100, "required_margin_db")
    eta = positive!(mode["net_bits_per_symbol"], "net_bits_per_symbol")
    alpha = bounded!(mode["roll_off"], 0, 1, "roll_off")
    required = required_es!(mode["threshold"])
    implementation = bounded!(mode["implementation_loss_db"], 0, 300, "implementation_loss_db")
    modulation = bounded!(mode["modulation_loss_db"], 0, 300, "modulation_loss_db")
    base = required + implementation + modulation + margin_db
    rates = mode["symbol_rates_sps"]

    unless is_list(rates) and rates != [],
      do: raise(ArgumentError, "symbol_rates_sps needs a nonempty list")

    rates = rates |> Enum.map(&positive!(&1, "symbol rate")) |> Enum.sort()
    if Enum.dedup(rates) != rates, do: raise(ArgumentError, "duplicate symbol rate")

    rows =
      for rs <- rates,
          rs <= allocated_hz,
          occupied = rs * (1 + alpha),
          occupied <= allocated_hz do
        log_rs = 10 * :math.log10(rs)
        info = positive!(rs * eta, "information rate")
        {base + log_rs, rs, info, occupied, log_rs}
      end

    if rows == [], do: raise(ArgumentError, "no symbol rate fits allocated bandwidth")
    %__MODULE__{rows: List.to_tuple(rows), required_es_n0_db: required}
  rescue
    ArithmeticError -> raise ArgumentError, "transmission arithmetic must remain finite"
  end

  @doc """
  Return {zero-based row index, remaining policy margin in dB}. Below all thresholds,
  return {:below_threshold, negative margin} relative to the slowest eligible row.
  Each row contains closure C/N0, symbol rate, information rate, occupied Hz and 10 log10(Rs).
  """
  def evaluate(%__MODULE__{rows: rows}, cn0) do
    index = search(rows, cn0, 0, tuple_size(rows)) - 1

    if index < 0 do
      {:below_threshold, cn0 - elem(elem(rows, 0), 0)}
    else
      {index, cn0 - elem(elem(rows, index), 0)}
    end
  end

  defp search(_rows, _cn0, lo, lo), do: lo

  defp search(rows, cn0, lo, hi) do
    mid = div(lo + hi, 2)

    if elem(elem(rows, mid), 0) <= cn0,
      do: search(rows, cn0, mid + 1, hi),
      else: search(rows, cn0, lo, mid)
  end

  defp required_es!(%{"basis" => basis} = threshold) when basis in ["eb_n0", "es_n0"] do
    keys = ~w(basis value_db target)

    fields!(
      threshold,
      if(basis == "eb_n0", do: ["reference_bits_per_symbol" | keys], else: keys),
      "threshold"
    )

    target = threshold["target"]
    fields!(target, ~w(metric probability), "target")
    unless target["metric"] in ~w(ber fer per), do: raise(ArgumentError, "invalid error metric")
    probability = positive!(target["probability"], "target probability")
    if probability >= 1, do: raise(ArgumentError, "target probability must be less than one")
    value = bounded!(threshold["value_db"], -300, 300, "threshold.value_db")

    case basis do
      "es_n0" ->
        value

      "eb_n0" ->
        reference = positive!(threshold["reference_bits_per_symbol"], "reference_bits_per_symbol")
        value + 10 * :math.log10(reference)
    end
  end

  defp required_es!(_), do: raise(ArgumentError, "threshold basis must be es_n0 or eb_n0")

  defp fields!(map, keys, scope) do
    unless is_map(map) and map_size(map) == length(keys) and
             Enum.all?(keys, &Map.has_key?(map, &1)),
           do: raise(ArgumentError, "#{scope} expects fields #{inspect(keys)}")
  end

  defp positive!(v, _) when is_number(v) and v > 0 and v <= @finite, do: v / 1
  defp positive!(_, name), do: raise(ArgumentError, "#{name} must be positive and finite")
  defp bounded!(v, lo, hi, _) when is_number(v) and v >= lo and v <= hi, do: v
  defp bounded!(_, lo, hi, name), do: raise(ArgumentError, "#{name} must be in [#{lo}, #{hi}]")
end
