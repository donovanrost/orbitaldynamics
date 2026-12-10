defmodule Orbital.Link.RadioPath do
  @moduledoc false
  def free_space_loss_db(range_m, frequency_hz) do
    20.0 *
      (:math.log10(4.0 * :math.pi()) + :math.log10(range_m) +
         :math.log10(frequency_hz) - :math.log10(299_792_458.0))
  end

  def noise_density_dbw_hz(k), do: 10.0 * (:math.log10(1.380649e-23) + :math.log10(k))
  def received_power_dbw(eirp, gain, fspl, losses), do: eirp + gain - fspl - losses
end
