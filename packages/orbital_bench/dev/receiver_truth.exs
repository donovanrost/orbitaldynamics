# Ground-only generator. Scoring starts four seconds into each padded arc.
defmodule ReceiverTruth do
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.Epoch

  @field "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/goce20.gfc"

  def terms(dir) do
    Code.require_file("force_terms.exs", __DIR__)
    apply(ForceTerms, :generate, [dir, @field])
  end

  def generate(dir) do
    scenarios = [
      {400, 53.13010235415598, 0, 0},
      {550, 97.6, 70, 0},
      {800, 89, 150, 0},
      {460, 35, 250, 0.02}
    ]

    forces = EstimationBench.full(EstimationBench.scenario(1808, 1), @field)

    for {{height, inclination, node, e}, index} <- Enum.with_index(scenarios) do
      base = EstimationBench.scenario(1808, 1)
      t = index * 7200
      i = inclination * :math.pi() / 180
      a = node * :math.pi() / 180
      r = 6378.1363 + height
      v = :math.sqrt(398_600.4418 * (1 + e) / r)

      state = %{
        base.initial_state
        | epoch: Epoch.add(base.initial_state.epoch, t),
          position_km: {r * :math.cos(a), r * :math.sin(a), 0.0},
          velocity_km_s:
            {-v * :math.sin(a) * :math.cos(i), v * :math.cos(a) * :math.cos(i), v * :math.sin(i)}
      }

      s = %{base | initial_state: state}

      for {name, models, scale} <- [
            {"full", forces, 1},
            {"half", forces, 0.5},
            {"zonal", [{Numerical.Gravity, degree: 2}], 1}
          ] do
        method =
          {Numerical.DOP853,
           max_step_s: 5,
           rel: scale * 1.0e-13,
           abs_position_km: scale * 1.0e-10,
           abs_velocity_km_s: scale * 1.0e-13}

        {:ok, arc} = Numerical.propagate(s, models, method)
        1809 = length(arc.states)
        origin = Epoch.convert!(state.epoch, :gps)

        for {row, sec} <- Enum.with_index(arc.states) do
          true = row.frame == state.frame
          true = Epoch.diff(Epoch.convert!(row.epoch, :gps), origin) == sec
        end

        data =
          for row <- arc.states,
              x <- Tuple.to_list(row.position_km) ++ Tuple.to_list(row.velocity_km_s),
              into: <<>>,
              do: <<x::little-float>>

        File.write!(Path.join(dir, "#{name}#{index}"), data)
      end
    end
  end
end
