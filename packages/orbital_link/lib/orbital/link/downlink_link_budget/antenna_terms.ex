defmodule Orbital.Link.DownlinkLinkBudget.AntennaTerms do
  @moduledoc """
  Scalar link terms and a bridge to the point-budget contract. Use outward
  terminal-to-peer unit directions at each end. Preserve the returned breakdown
  alongside the budget when individual antenna losses matter.
  """
  alias Orbital.Link.{Antenna, DownlinkLinkBudget, Polarization}

  @doc "Effective isotropic radiated power in dBW."
  def eirp_dbw(power_w, gain_dbi, line_loss_db)
      when is_number(power_w) and power_w > 0 and is_number(line_loss_db) and line_loss_db >= 0,
      do: 10 * :math.log10(power_w) + gain_dbi - line_loss_db

  @doc "Directional receive figure of merit in dB/K at the supplied system temperature."
  def g_over_t_db_k(gain_dbi, temp_k) when is_number(temp_k) and temp_k > 0,
    do: gain_dbi - 10 * :math.log10(temp_k)

  @doc """
  Fold {pattern, direction} at each end, polarization coupling and existing
  explicit losses into v1 peak gains and total loss. A polarization null is
  a no-link result. Other envelope failures indicate v1 cannot express the sample.
  """
  def fold(tx, rx, plf, other_losses_db \\ 0.0)
  def fold(_, _, plf, _) when plf == 0, do: {:error, :no_link}

  def fold({tx, toward_rx}, {rx, toward_tx}, plf, other)
      when is_number(other) and other >= 0 and is_number(plf) and plf > 0 and plf <= 1 do
    tp = Antenna.peak_gain_dbi(tx)
    rp = Antenna.peak_gain_dbi(rx)
    tl = tp - Antenna.gain_dbi(tx, toward_rx)
    rl = rp - Antenna.gain_dbi(rx, toward_tx)
    pol = Polarization.loss_db(plf)
    total = tl + rl + pol + other
    limits = DownlinkLinkBudget.input_envelopes()
    gain = limits["antenna_gain_dbi"]

    cond do
      min(tp, rp) < gain["minimum"] or max(tp, rp) > gain["maximum"] ->
        {:error, :peak_outside_envelope}

      total > limits["explicit_losses_db"]["maximum"] ->
        {:error, :loss_outside_envelope}

      true ->
        {:ok,
         %{
           transmit_gain_dbi: tp,
           receive_gain_dbi: rp,
           transmit_pointing_loss_db: tl,
           receive_pointing_loss_db: rl,
           polarization_loss_db: pol,
           other_losses_db: other,
           explicit_losses_db: total
         }}
    end
  end

  def fold(_, _, _, _), do: {:error, :invalid_loss}
end
