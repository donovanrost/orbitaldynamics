defmodule Orbital.MissionReference.PlanRevision.HorizonExtension do
  @moduledoc "Explicit finite Earth/J2 coverage extension; saved checkpoints check overlap, not continuous accuracy."
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Support, as: S
  alias Orbital.MissionReference.PlanRevision.Snapshot
  alias Orbital.Astro.Environment.CachedEnvironment
  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider
  alias Orbital.Foundation.Epoch

  def recipe(m, s) do
    %{
      "epoch_s" => m["epoch_s"],
      "solar_year_s" => m["solar_year_s"],
      "resolution_level" => s["resolution_level"],
      "assets" =>
        Enum.map(
          m["assets"],
          &Map.take(
            &1,
            ~w(id initial_state altitude_km local_time_ascending_node_h initial_argument_of_latitude_deg dry_mass_kg)
          )
        )
    }
  end

  def capture(m, s, p) do
    case s["rolling_horizon"] do
      nil ->
        nil

      policy ->
        S.fields!(policy, ~w(provider sample_step_s max_samples_per_asset), "rolling horizon")

        unless policy["provider"] == "reference_j2",
          do: raise(ArgumentError, "unsupported trajectory extension provider")

        step = Arguments.positive!(policy["sample_step_s"], "coverage sample step")
        limit = policy["max_samples_per_asset"]

        unless is_integer(limit) and limit in 2..512,
          do: raise(ArgumentError, "coverage sample bound must be 2..512")

        n = round(m["duration_s"] / step)

        unless n >= 1 and n + 1 <= limit and abs(n * step - m["duration_s"]) <= 1.0e-8,
          do:
            raise(
              ArgumentError,
              "coverage end must align with the bounded coverage checkpoint grid"
            )

        h = s["horizon"]
        guard_s = 2 * s["attitude"]["derivative_step_s"]

        unless h["starts_at_s"] >= m["epoch_s"] and
                 h["ends_at_s"] + guard_s <= m["epoch_s"] + m["duration_s"],
               do:
                 raise(
                   ArgumentError,
                   "trajectory coverage must include the horizon and derivative lookahead"
                 )

        sampler = Keyword.fetch!(p.options, :window_refinement).state_at
        times = Enum.map(0..n, &(m["epoch_s"] + &1 * step))
        {:ok, dataset} = Provider.load(Provider.checked_in_options())

        environment =
          Enum.map(times, fn t ->
            {:ok, e} = CachedEnvironment.at(Epoch.new!(t, :utc), dataset)

            %{
              "epoch_s" => t,
              "sun_direction" => e.sun_direction,
              "inertial_to_itrf" => Enum.map(Tuple.to_list(e.to_fixed), &Tuple.to_list/1)
            }
          end)

        assets =
          Map.new(p.assets, fn a ->
            rows =
              Enum.map(times, fn t ->
                {:ok, state} = sampler.(a, t)

                unless state.frame == Orbital.Foundation.Frame.earth_inertial_j2000() and
                         state.epoch.scale == :utc,
                       do: raise(ArgumentError, "trajectory checkpoint frame/scale mismatch")

                %{
                  "epoch_s" => t,
                  "position_km" => Tuple.to_list(state.position_km),
                  "velocity_km_s" => Tuple.to_list(state.velocity_km_s)
                }
              end)

            {a.id, rows}
          end)

        %{
          "provider" => "reference_j2",
          "frame" => "eci_j2000",
          "time_scale" => "utc",
          "starts_at_s" => m["epoch_s"],
          "ends_at_s" => m["epoch_s"] + m["duration_s"],
          "recipe_sha256" => Snapshot.digest(recipe(m, s)),
          "environment_identity" =>
            Orbital.Artifact.JsonSafety.normalize_input!(
              CachedEnvironment.describe(dataset),
              "coverage environment identity"
            ),
          "environment_samples" => environment,
          "assets" => assets,
          "sample_step_s" => step,
          "scope" => "finite_saved_checkpoints_not_continuous_validation"
        }
    end
  end
end
