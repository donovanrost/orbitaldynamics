defmodule Orbital.Astro.ForceModels.ThirdBody.Kernel do
  @moduledoc false

  # Distances are km; gm is km³/s². The derivative is per km of spacecraft displacement.
  def evaluate(gm, {sx, sy, sz}, {rx, ry, rz}, partials?) do
    dx = sx - rx
    dy = sy - ry
    dz = sz - rz
    d2 = dx * dx + dy * dy + dz * dz
    s2 = sx * sx + sy * sy + sz * sz

    cond do
      d2 == 0 ->
        {:error, :third_body_encounter}

      s2 == 0 ->
        {:error, :zero_third_body_range}

      true ->
        d3 = d2 * :math.sqrt(d2)
        s3 = s2 * :math.sqrt(s2)
        k = gm / d3

        acceleration =
          if d2 < 0.25 * s2 or d2 > 4 * s2 do
            # The direct and indirect fields differ by at least a factor of four.
            h = gm / s3
            {k * dx - h * sx, k * dy - h * sy, k * dz - h * sz}
          else
            q = (rx * (rx - 2 * sx) + ry * (ry - 2 * sy) + rz * (rz - 2 * sz)) / s2
            f = q * (3 + q * (3 + q)) / (1 + d3 / s3)
            {-k * (rx + f * sx), -k * (ry + f * sy), -k * (rz + f * sz)}
          end

        if partials? do
          c = 3 * k / d2
          xy = c * dx * dy
          xz = c * dx * dz
          yz = c * dy * dz

          {acceleration,
           {c * dx * dx - k, xy, xz, xy, c * dy * dy - k, yz, xz, yz, c * dz * dz - k}}
        else
          acceleration
        end
    end
  end
end
