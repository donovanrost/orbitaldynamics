defmodule Orbital.Transceiver.Models.Transceiver do
  @moduledoc "Nadir-pointing spacecraft with an ideal cone-limited dual-band transceiver."
  @behaviour Orbital.MissionAnalysis.Model
  alias Orbital.Astro.SphericalScene
  alias Orbital.Link.Antenna
  alias Orbital.Attitude.{Alignment, Law}
  alias Orbital.MissionAnalysis.{Evaluation, Support, Path}
  alias Orbital.Transceiver.Budget

  def id, do: "mission_analysis.model.transceiver"

  def capabilities,
    do: %{
      "id" => "fixed_clock.v1",
      "validation_level" => "unvalidated_analytic_estimate",
      "outcomes" => ~w(link_margin_db information_rate_bit_s),
      "pointing_model" => "nadir"
    }

  def contact_rate(session), do: session.rate

  def contact_sample(state, session, config) do
    {:ok, env} = SphericalScene.environment_at(session.scene, state)
    law = pointing_law(session, config)
    {:ok, k} = Law.resolve(law, state, session, false)

    {:ok, e} =
      evaluate_attitude(state, nil, session, %{
        "quaternion_wxyz" => k.quaternion,
        "body_to_payload_quaternion" => law.mount
      })

    if Evaluation.feasible?(e) do
      %{
        "position_km" => Tuple.to_list(state.position_km),
        "to_fixed" => Enum.map(Tuple.to_list(env.to_fixed), &Tuple.to_list/1),
        "quaternion_wxyz" => Tuple.to_list(k.quaternion),
        "margin_db" => e.metrics["link_margin_db"]
      }
    else
      :ineligible
    end
  end

  def discovery, do: Orbital.Transceiver.Discovery
  def pair_screen, do: Orbital.MissionAnalysis.SampledScreen
  def shared_search_key(request), do: Support.search_key(request)
  def operating_conditions, do: []
  def design_parameters, do: %{"maximum_residual_look_angle_deg" => "deg"}

  @facts ~w(receive_frequency_hz transmit_frequency_hz receive_bandwidth_hz transmit_bandwidth_hz peak_gain_dbi hpbw_deg floor_dbi polarization_ratio steering_limit_deg idle_power_w receive_power_w transmit_power_w rf_power_w feeder_loss_db system_temperature_k)
  @units ~w(Hz Hz Hz Hz dBi deg dBi 1 deg W W W W dB K)
  def fidelity_declaration do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "fixed_clock.v1"},
      "component_kinds" => ["transceiver"],
      "binding_parameters" =>
        Map.new(Enum.zip(@facts, @units), fn {k, u} ->
          {k,
           %{
             "unit" => u,
             "property" => k,
             "required" => true,
             "description" => "Transceiver " <> String.replace(k, "_", " ")
           }}
        end),
      "not_represented" => [
        %{
          "id" => "interference",
          "properties" => ["interference"],
          "conditions" => [],
          "description" => "Isolated one-way channel."
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "properties" => ["mass"],
          "conditions" => [],
          "description" => "Accounted for in dry mass."
        }
      ]
    }
  end

  def payload!(h) do
    Support.fields!(
      h,
      @facts ++ Map.keys(design_parameters()) ++ Map.keys(Map.take(h, ["antenna_boresight_body"])),
      "transceiver hardware"
    )

    for dir <- ~w(receive transmit) do
      f = Support.number!(h, dir <> "_frequency_hz", 1, 1.0e13)
      Support.number!(h, dir <> "_bandwidth_hz", 1, f)
    end

    idle = Support.number!(h, "idle_power_w", 0, 1.0e9)
    Support.number!(h, "receive_power_w", idle, 1.0e9)
    tx = Support.number!(h, "transmit_power_w", idle, 1.0e9)
    Support.number!(h, "rf_power_w", 1.0e-12, tx)
    Support.number!(h, "feeder_loss_db", 0, 300)
    Support.number!(h, "system_temperature_k", 0.001, 1.0e9)
    Support.number!(h, "polarization_ratio", -1, 1)
    peak = Support.number!(h, "peak_gain_dbi", -100, 100)
    width = Support.number!(h, "hpbw_deg", 1.0e-6, 179.999999)
    floor = Support.number!(h, "floor_dbi", -300, peak)

    %{
      boresight:
        if(Map.has_key?(h, "antenna_boresight_body"),
          do: Orbital.Foundation.Arguments.unit!(h["antenna_boresight_body"], "antenna boresight")
        ),
      pattern: Antenna.cosine_hpbw(peak, width, floor),
      steering: Support.number!(h, "steering_limit_deg", 0, 90),
      cap: Support.number!(h, "maximum_residual_look_angle_deg", 0, 90)
    }
  end

  def idle_parameters(h) do
    payload!(h)
    %{"power_load_w" => h["idle_power_w"], "data_rate_bit_s" => 0}
  end

  def activity_parameters(request, h) do
    p = request.parameters
    dir = p["direction"]
    rate = Budget.clock!(p, h).information_rate_bps

    loads = %{
      "power_load_w" => h[dir <> "_power_w"] - h["idle_power_w"],
      "transceiver_direction" => dir,
      "data_rate_bit_s" => if(dir == "receive", do: rate, else: 0)
    }

    if dir == "transmit" and p["from_storage"] == true,
      do: Map.put(loads, "delivery_rate_bit_s", rate),
      else: loads
  end

  def prepare(request, h, %SphericalScene{} = scene) do
    geometry = Support.context!(request, scene)
    hardware = payload!(h)
    p = request.parameters

    mask =
      max(
        request.subject.minimum_elevation_deg,
        Support.number!(p, "minimum_elevation_deg", 0, 90)
      )

    session =
      hardware
      |> Map.merge(Budget.prepare(p, h, mask))
      |> Map.merge(%{
        scene: scene,
        prepared_site: SphericalScene.site_constants(scene, request.subject),
        min_elevation: mask
      })

    {:ok, session,
     %{
       "geometry" => geometry,
       "payload" => h,
       "requirements" => p,
       "known_limits" => [
         "ideal cone steering on a nadir bus",
         "worst relative polarization tilt",
         "fixed noise temperature and clock"
       ]
     }}
  end

  def prepare(_, _, _), do: {:error, :transceiver_requires_spherical_scene}

  def evaluate(state, previous, s) do
    with {:ok, row} <- evaluate_raw(state, previous, s) do
      {:ok, Evaluation.new!(row.checks, row.metrics)}
    end
  end

  # Opportunity.Functions validates each observation at its own boundary.
  def evaluate_raw(state, _, s), do: evaluate_pose(state, s, nil)

  def evaluate_attitude(state, _, s, point), do: evaluate_pose(state, s, point)

  defp evaluate_pose(state, s, point) do
    with {:ok, g} <- SphericalScene.at_prepared(s.scene, state, s.prepared_site) do
      look =
        if point do
          axis = s.boresight || Alignment.boresight(point["body_to_payload_quaternion"])
          Alignment.error_deg(point["quaternion_wxyz"], axis, g.target_direction)
        else
          g.off_nadir_deg
        end

      angle = max(0.0, look - s.steering)
      {margin, metrics} = Budget.sample(s, g, angle)

      checks = [
        Support.check(
          "minimum_elevation_deg",
          g.elevation_deg >= s.min_elevation,
          g.elevation_deg,
          s.min_elevation,
          :min,
          "deg"
        ),
        Support.check(
          "maximum_residual_look_angle_deg",
          angle <= s.cap,
          angle,
          s.cap,
          :max,
          "deg"
        ),
        Support.check("polarization_coupling", s.coupling > 0, s.coupling, 0, :strict_min, "1"),
        Support.check("link_margin_db", is_number(margin) and margin >= 0, margin, 0, :min, "dB")
      ]

      metrics =
        if point,
          do: Map.put(metrics, "target_inertial", Tuple.to_list(g.target_direction)),
          else: metrics

      {:ok, %Evaluation{checks: checks, metrics: Map.merge(SphericalScene.metrics(g), metrics)}}
    end
  end

  def opportunity_functions(s, source, lookback) do
    specs = [
      {"minimum_elevation_deg", "deg", 1.0e-9},
      {"maximum_residual_look_angle_deg", "deg", 1.0e-9},
      {"polarization_coupling", "1", 0, true},
      {"link_margin_db", "dB", 1.0e-9}
    ]

    {:ok,
     Orbital.MissionAnalysis.Opportunity.Functions.from_evaluation(
       __MODULE__,
       s,
       source,
       lookback,
       specs
     )}
  end

  def pointing_law(session, config) do
    Orbital.Attitude.Law.mounted(:nadir, config, session.scene)
  end

  def activity_mode(mode, s) do
    direction = mode["parameters"]["transceiver_direction"]

    status =
      case direction do
        nil -> :unknown
        d when d == s.direction -> :supported
        _ -> :violated
      end

    {:ok,
     Path.Result.build(
       [
         %Path.CheckResult{
           id: "service_operating_mode",
           status: status,
           details: %{"direction" => direction || :null}
         }
       ],
       %{"mode" => mode}
     )}
  end
end
