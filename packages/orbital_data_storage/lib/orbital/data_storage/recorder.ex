defmodule Orbital.DataStorage.Recorder do
  @moduledoc """
  Mass balance for one bounded recorder with simultaneous writing and playback.
  Flow inputs are nonnegative net information rates (bit/s), time is seconds and
  initial fill lies between zero and capacity (bit). Excess incoming data is lost.
  """

  alias Orbital.Foundation.Units
  def bits(mb), do: mb * Units.bits_per_megabyte()
  def megabytes(bits), do: bits / Units.bits_per_megabyte()

  def balance(stored, capacity, generated_rate, write_limit, offer, tx_cap, read_limit, dt) do
    write = min(write_limit, generated_rate)
    drain = min(min(offer, tx_cap), read_limit)
    net = (write - drain) * dt
    raw = stored + net
    # Evaluate headroom first so a sub-ULP write to a full recorder is detected.
    margin = capacity - stored - max(0.0, net)

    {min(capacity, max(0.0, raw)), min(write * dt, capacity - stored + drain * dt),
     min(drain * dt, stored + write * dt), max(0.0, -margin), (generated_rate - write) * dt,
     max(0.0, -raw), margin, drain}
  end

  @doc "Atomic simultaneous changes at one epoch, expressed as volumes in bits."
  def instant(stored, capacity, produced, offered) do
    balance(stored, capacity, produced, produced, offered, offered, offered, 1)
  end

  @doc "Lumped campaign activity at the decimal-MB interface."
  def instant_mb(start_mb, capacity_mb, produced_mb, offered_mb) do
    {fill, _, delivered, loss, _, empty, _, _} =
      instant(bits(start_mb), bits(capacity_mb), bits(produced_mb), bits(offered_mb))

    {megabytes(fill), megabytes(delivered), megabytes(loss), megabytes(empty)}
  end

  @doc """
  Apply an ordered list of atomic {produced, offered} pairs in decimal MB.
  Returns the same tuples as successive instant_mb/4 calls, with one native
  batch for the entire history. Inputs must be finite and nonnegative.
  """
  def instant_mb_series(_start_mb, _capacity_mb, []), do: []

  def instant_mb_series(start_mb, capacity_mb, changes) do
    # Convert before packing so integral link caps multiply exactly.
    packed =
      for change <- changes, into: <<>> do
        {produced, offered} = change
        <<bits(produced)::float-native, bits(offered)::float-native>>
      end

    result = Orbital.DataStorage.Native.apply_series(start_mb * 1.0, capacity_mb * 1.0, packed)

    for <<fill::float-native, delivered::float-native, overflow::float-native,
          empty::float-native <- result>>,
        do: {fill, delivered, overflow, empty}
  end

  @doc """
  Admitted rates as {duration, write rate, delivery rate} in chronological order.
  Takes rates after the independent bandwidth caps and splits at saturation.
  """
  def pieces(stored, capacity, write, drain, dt) do
    net = write - drain

    until_boundary =
      cond do
        net > 0 -> min(dt, (capacity - stored) / net)
        net < 0 -> min(dt, stored / -net)
        true -> dt
      end

    steady = min(write, drain)

    [{until_boundary, write, drain}, {dt - until_boundary, steady, steady}]
    |> Enum.reject(fn {duration, _, _} -> duration == 0 end)
  end
end
