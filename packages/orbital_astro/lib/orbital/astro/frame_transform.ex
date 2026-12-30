defmodule Orbital.Astro.FrameTransform do
  @moduledoc """
  Explicit geometric frame changes. Use transform/3 with a prepared Context,
  or prepare/4 and apply/3 to reuse one epoch for several states. Earth-only
  transform/4 also accepts an Earth orientation policy. Translations use
  geometric SPK states in ICRF axes and TDB, without relativistic scaling,
  light time or aberration. EME2000 includes the IAU 2006 frame bias.

  Use `{:fk5, parameters_or_timeline, :published_iau1980}` for the direct
  GCRF → MOD_FK5 → TOD_FK5 → GTOD_FK5 → ITRF reduction, or `:none` as
  the third element to omit observed offsets. The IERS tree instead reaches
  ITRF via CIO and requires published dψ/dε on FK5 nutation and GAST edges.
  Nominal FK5 on GCRS axes has no frame bias. All FK5 edges include rates.

  Kinematic TEME to celestial velocities include CIO tilt through ITRF.
  Vallado's TEME edge uses GMST82 for orientation and ERA spin with frozen
  polar motion for velocity. This omits equinox precession, about 7.09e-12
  rad/s at J2000 (50 µm/s at 7000 km and 0.30 mm/s at 42164 km).
  """
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}
  alias Orbital.Astro.FrameTransform.{Context, Graph, Kinematic, Prepared, Tree}
  alias Orbital.Astro.EarthOrientation
  alias Orbital.Astro.EarthOrientation.{Parameters, CIPTable}
  @fk5_names [:mod_fk5, :tod_fk5, :gtod_fk5]
  @cio EarthOrientation.capabilities()
  @position_absolute_tolerance_km 1.0e-9
  @velocity_absolute_tolerance_km_s 1.0e-12
  @round_trip_relative_scale_factor 1.0e-12
  @maximum_position_component_km 1.0e9
  @maximum_velocity_component_km_s 2.0e4
  @maximum_epoch_magnitude_s 1.0e12

  @doc """
  Transform packed XYZ positions (native float64 km triples) between GCRF
  or EME2000 and ITRF. Epochs are {scale, binary} with native signed int64
  seconds and femtoseconds per row. Supply a prepared Timeline. Returns
  {:ok, binary} in input order or {:error, {reason, zero_based_index}}.
  """
  def positions(points, epochs, from, to, timeline) when is_binary(points),
    do: __MODULE__.Batch.run(points, epochs, from, to, timeline)

  def positions(_, _, _, _, _), do: {:error, {:invalid_batch, 0}}

  @doc """
  Transform native float64 XYZ position (km) and velocity (km/s) pairs.
  As for positions/5, supply split epochs and a prepared Earth timeline.
  Uses prepare/4 arithmetic and reports the first failing zero-based row.
  """
  def states(rows, epochs, from, to, timeline) when is_binary(rows),
    do: __MODULE__.Batch.run(rows, epochs, from, to, timeline, 48)

  def states(_, _, _, _, _), do: {:error, {:invalid_batch, 0}}

  @doc "As positions/5, returning row-major native float64 rotation matrices (72 bytes each)."
  def rotations(epochs, from, to, timeline),
    do: __MODULE__.Batch.run(:matrices, epochs, from, to, timeline)

  def capabilities do
    frames = Graph.frames()

    graph = %{
      model: :geometric_frame_graph,
      validation_level: :analysis,
      lunar_orientation: [:de440_pa, :de440_me421, :iau_2009],
      known_limits: [:geometric_only, :no_relativistic_scaling, :quasi_inertial_mod_tod],
      frames: Enum.map(frames, &frame_evidence/1)
    }

    cio = @cio
    bias = bias_capabilities()

    iers = %{
      cio
      | supported_frame_pairs: Tree.pairs(:iers),
        model: :iers_frame_tree,
        eop_fields: cio.eop_fields ++ [:dpsi_mas, :deps_mas],
        known_limits: [:fk5_cio_closure, :quasi_inertial_mod_tod | cio.known_limits]
    }

    legacy = %{
      iers
      | eop_fields: [:ut1_utc_s, :xp_arcsec, :yp_arcsec, :dpsi_mas, :deps_mas, :lod_s],
        model: :iau_1976_1980_fk5,
        supported_frame_pairs: Tree.pairs(:fk5),
        known_limits: [:fk5_iau1976_1980]
    }

    nominal = %{
      bias
      | supported_frame_pairs: Tree.pairs(:model_only),
        model: :nominal_equinox_frames,
        known_limits: [:quasi_inertial_mod_tod, :fk5_iau1976_1980]
    }

    %{
      supported_bodies: Enum.uniq(Enum.map(frames, & &1.center)),
      supported_time_scales: Epoch.scales(),
      supported_frame_pairs: Tree.pairs(frames),
      supported_numeric_envelope: %{
        state: %{
          position_component_abs_max_km: @maximum_position_component_km,
          velocity_component_abs_max_km_s: @maximum_velocity_component_km_s,
          epoch_abs_max_s_since_j2000: @maximum_epoch_magnitude_s
        },
        bound_policy: :inclusive
      },
      known_limits: [:input_envelope_not_closed_under_transform, :not_flight_certified],
      paths: %{
        fk5: legacy,
        graph: graph,
        iers_cio: cio,
        frame_bias: bias,
        iers: iers,
        model_only: nominal
      }
    }
  end

  defp bias_capabilities do
    %{
      model: :iau_2006_frame_bias,
      validation_level: :analysis,
      supported_time_scales: Epoch.scales(),
      supported_frame_pairs: [
        %{source: :gcrf, target: :eci_j2000},
        %{source: :eci_j2000, target: :gcrf}
      ],
      known_limits: [:fixed_mean_j2000_bias_only]
    }
  end

  def transform(%StateVector{} = state, %Frame{} = target, %Context{} = context) do
    with :ok <- validate_state(state) do
      change(state, target, context)
    end
  end

  def transform(%StateVector{} = state, target, body, %EarthOrientation.Timeline{} = timeline) do
    with {:ok, params, source} <- Tree.timeline_parameters(timeline, state.epoch),
         {:ok, result} <-
           earth_change(state, target, body, {:iers, params, timeline.cip}, timeline.packed) do
      {:ok, put_in(result, [:evidence, :eop_source], source)}
    end
  end

  def transform(
        %StateVector{} = state,
        target,
        body,
        {:fk5, %EarthOrientation.Timeline{} = timeline, choice}
      ) do
    with {:ok, p, source} <- Tree.timeline_parameters(timeline, state.epoch),
         {:ok, result} <- transform(state, target, body, {:fk5, p, choice}) do
      {:ok, put_in(result, [:evidence, :eop_source], source)}
    end
  end

  def transform(state, target, body, %Parameters{} = eop),
    do: transform(state, target, body, {:iers, eop, :exact})

  def transform(%StateVector{} = state, %Frame{} = target, %CentralBody{} = body, policy)
      when policy in [:model_only, :frame_bias] or
             (is_tuple(policy) and tuple_size(policy) == 3 and elem(policy, 0) in [:iers, :fk5]) do
    earth_change(state, target, body, policy, nil)
  end

  def transform(_, _, _, _), do: {:error, {:invalid_input, :frame_transform}}

  defp earth_change(state, %Frame{} = target, %CentralBody{} = body, policy, packed) do
    with :ok <- validate_state(state),
         :ok <- validate_central_body(body) do
      change(state, target, policy, packed)
    end
  end

  defp earth_change(_, _, _, _, _), do: {:error, {:invalid_input, :frame_transform}}

  defp apply_state(state, target, policy, packed) do
    Kinematic.transform(state, target, policy, packed) ||
      with {:ok, rotation} <- prepare(state.frame, target, state.epoch, policy) do
        {:ok, rotation, Prepared.apply(rotation, state.position_km, state.velocity_km_s)}
      end
  end

  defp change(state, target, policy, packed \\ nil) do
    with {:ok, rotation, output} <- apply_state(state, target, policy, packed) do
      transformed = oriented_state(state, target, output)

      recovered =
        oriented_state(
          transformed,
          state.frame,
          Prepared.unapply(rotation, transformed.position_km, transformed.velocity_km_s)
        )

      rate = Vector3.norm(rotation.omega)
      round_trip = compare_round_trip(state, transformed, recovered, rate)

      with :ok <- validate_round_trip(round_trip) do
        evidence =
          Map.merge(metadata(policy, state.frame, target, rotation.tt, state.epoch), %{
            source_frame: frame_evidence(state.frame),
            target_frame: frame_evidence(target),
            tt: rotation.tt,
            ut1: rotation.ut1,
            round_trip: round_trip,
            rotation_rate_rad_s: rate
          })

        {:ok, %{state: transformed, evidence: evidence}}
      end
    end
  rescue
    ArithmeticError -> {:error, {:unsupported_state, :earth_orientation_out_of_range}}
  end

  @doc """
  Prepare one source-to-target rotation at an epoch. Use :model_only for the nominal
  TT equator/equinox frames or an IERS policy for paths through ITRF.
  TEME follows Vallado et al., AIAA 2006-6753 Rev 2, Appendix C (GMST82 and polar
  motion without s′). Rev 3's alternative kinematic equinox term is omitted.
  MOD and TOD remain quasi-inertial. The CIO edge differentiates celestial motion,
  ERA and polar motion. TEME to celestial frames follows that edge through ITRF.
  """

  def prepare(%Frame{} = src, %Frame{} = dst, %Epoch{} = epoch, %Context{} = c),
    do: Graph.prepare(src, dst, epoch, c)

  def prepare(%Frame{} = src, %Frame{} = dst, %Epoch{} = epoch, policy),
    do: Tree.prepare(src, dst, epoch, policy)

  def prepare(_, _, _, _), do: {:error, {:invalid_input, :frame_transform}}
  defdelegate apply(rotation, r, v), to: Prepared
  defdelegate position(rotation, r), to: Prepared

  defp metadata(%Context{} = c, src, dst, tt, epoch) do
    graph = %{model: :geometric_frame_graph, sources: Context.describe(c)}

    a = Graph.earth_frame(src)
    b = Graph.earth_frame(dst)

    if a != b and
         (a.name in @fk5_names or b.name in @fk5_names or
            (match?({:fk5, _, _}, c.earth) and :itrf in [a.name, b.name])) do
      policy =
        case c.earth do
          nil ->
            :model_only

          %Parameters{} = p ->
            {:iers, p, :exact}

          %EarthOrientation.Timeline{} = tl ->
            {:ok, p, _} = Tree.timeline_parameters(tl, epoch)
            {:iers, p, tl.cip}

          {:fk5, %EarthOrientation.Timeline{} = tl, choice} ->
            {:ok, p, _} = Tree.timeline_parameters(tl, epoch)
            {:fk5, p, choice}

          other ->
            other
        end

      Map.put(graph, :earth, metadata(policy, a, b, tt, epoch))
    else
      graph
    end
  end

  defp metadata({:fk5, p, choice}, src, dst, tt, _) do
    base = %{
      model: :iau_1976_1980_fk5,
      validation_level: :analysis,
      known_limits: [],
      eop: p.supplied,
      rates: Parameters.rates(p),
      subdaily: EarthOrientation.Subdaily.describe(p.subdaily)
    }

    fk5_metadata(base, src, dst, p, choice, tt, true)
  end

  defp metadata(:model_only, src, dst, tt, _)
       when src.name in @fk5_names or dst.name in @fk5_names do
    limits =
      if src.name in [:mod, :tod] or dst.name in [:mod, :tod],
        do: [:no_precession_nutation_rates],
        else: []

    fk5_metadata(
      %{model: :iau_1976_1980_fk5, known_limits: limits, validation_level: :analysis},
      src,
      dst,
      nil,
      :none,
      tt,
      false
    )
  end

  defp metadata(:frame_bias, _, _, _, _),
    do: Map.take(bias_capabilities(), [:model, :known_limits, :validation_level])

  defp metadata(:model_only, _, _, _, _),
    do: %{
      model: :iau_2006_2000a_nominal,
      known_limits: [:no_precession_nutation_rates],
      validation_level: :analysis
    }

  defp metadata({:iers, p, source}, src, dst, tt, _) do
    cio = @cio

    classic =
      src.name in [:gcrf, :eci_j2000, :itrf] and dst.name in [:gcrf, :eci_j2000, :itrf] and
        :itrf in [src.name, dst.name]

    limits =
      if src.name in [:mod, :tod] or dst.name in [:mod, :tod],
        do: [:quasi_inertial_mod_tod | cio.known_limits],
        else: cio.known_limits

    limits =
      if :teme in [src.name, dst.name], do: [:teme_vallado_rev2_gmst82 | limits], else: limits

    base = %{
      model: if(classic, do: cio.model, else: :iers_frame_tree),
      validation_level: cio.validation_level,
      known_limits: limits,
      eop: p.supplied,
      rates: Parameters.rates(p),
      subdaily: EarthOrientation.Subdaily.describe(p.subdaily),
      cip_source: cip_evidence(source)
    }

    if src.name in @fk5_names or dst.name in @fk5_names do
      fk5_metadata(base, src, dst, p, :published_iau1980, tt, false)
    else
      base
    end
  end

  defp fk5_metadata(base, src, dst, p, choice, tt, legacy?) do
    edges = Tree.fk5_edges(src, dst, legacy?)
    closure = not legacy? and (src.name in [:itrf, :teme] or dst.name in [:itrf, :teme])
    limits = [:fk5_iau1976_1980 | base.known_limits]
    limits = if closure, do: [:fk5_cio_closure | limits], else: limits

    {use, product, dp, de} =
      cond do
        :nutation not in edges and :sidereal not in edges ->
          {:not_applicable, nil, nil, nil}

        choice == :none ->
          {:none, nil, 0.0, 0.0}

        true ->
          {dp, de, _, _} = p.fk5
          {choice, p.pole_product, dp, de}
      end

    result =
      Map.merge(base, %{
        known_limits: limits,
        fk5_pole: %{choice: use, source_product: product, dpsi_rad: dp, deps_rad: de}
      })

    if :sidereal in edges do
      Map.put(result, :equation_of_equinoxes, %{
        model: :iau1994,
        complementary_terms: EarthOrientation.FK5.complementary?(Epoch.to_seconds(tt)),
        pole_correction: use == :published_iau1980
      })
    else
      result
    end
  end

  defp cip_evidence(:exact), do: :exact
  defp cip_evidence(%CIPTable{step_s: step}), do: %{method: :lagrange, degree: 5, step_s: step}

  defp oriented_state(state, target, {p, v}) do
    %{state | frame: target, position_km: p, velocity_km_s: v}
  end

  defp validate_state(%StateVector{
         position_km: position_km,
         velocity_km_s: velocity_km_s,
         epoch: %Epoch{} = epoch,
         frame: %Frame{}
       }) do
    position_status =
      vector_components_status(position_km, @maximum_position_component_km)

    velocity_status =
      vector_components_status(velocity_km_s, @maximum_velocity_component_km_s)

    cond do
      position_status == :invalid or velocity_status == :invalid or
        not is_integer(epoch.seconds) or not is_integer(epoch.femtoseconds) or
          epoch.femtoseconds not in 0..999_999_999_999_999 ->
        {:error, {:invalid_state, :state_vector}}

      position_status == :out_of_range ->
        {:error, {:unsupported_state, :position_km}}

      velocity_status == :out_of_range ->
        {:error, {:unsupported_state, :velocity_km_s}}

      epoch.seconds < -@maximum_epoch_magnitude_s or epoch.seconds > @maximum_epoch_magnitude_s or
          (epoch.seconds == @maximum_epoch_magnitude_s and epoch.femtoseconds != 0) ->
        {:error, {:unsupported_time, :seconds_since_j2000}}

      true ->
        :ok
    end
  end

  defp validate_state(%StateVector{}), do: {:error, {:invalid_state, :state_vector}}

  defp validate_central_body(%CentralBody{} = central_body) do
    case Map.fetch(central_body, :name) do
      {:ok, name} when is_atom(name) ->
        if name == :earth do
          with :ok <- validate_positive_central_body_field(central_body, :mu_km3_s2),
               :ok <-
                 validate_nil_or_positive_central_body_field(
                   central_body,
                   :equatorial_radius_km
                 ),
               :ok <- validate_nil_or_non_negative_central_body_field(central_body, :j2) do
            :ok
          end
        else
          {:error, {:unsupported_central_body, name}}
        end

      _missing_or_invalid_name ->
        {:error, {:invalid_central_body, :name}}
    end
  end

  defp validate_positive_central_body_field(central_body, field) do
    case Map.fetch(central_body, field) do
      {:ok, value} ->
        if positive_number?(value),
          do: :ok,
          else: {:error, {:invalid_central_body, field}}

      :error ->
        {:error, {:invalid_central_body, field}}
    end
  end

  defp validate_nil_or_positive_central_body_field(central_body, field) do
    case Map.fetch(central_body, field) do
      {:ok, nil} ->
        :ok

      {:ok, value} ->
        if positive_number?(value),
          do: :ok,
          else: {:error, {:invalid_central_body, field}}

      :error ->
        {:error, {:invalid_central_body, field}}
    end
  end

  defp validate_nil_or_non_negative_central_body_field(central_body, field) do
    case Map.fetch(central_body, field) do
      {:ok, nil} ->
        :ok

      {:ok, value} ->
        if non_negative_number?(value),
          do: :ok,
          else: {:error, {:invalid_central_body, field}}

      :error ->
        {:error, {:invalid_central_body, field}}
    end
  end

  defp compare_round_trip(source, transformed, round_trip_state, rate_rad_s) do
    position_error_km =
      round_trip_state.position_km
      |> Vector3.subtract(source.position_km)
      |> Vector3.norm()

    velocity_error_km_s =
      round_trip_state.velocity_km_s
      |> Vector3.subtract(source.velocity_km_s)
      |> Vector3.norm()

    position_scale_km =
      maximum_vector_norm([
        source.position_km,
        transformed.position_km,
        round_trip_state.position_km
      ])

    velocity_scale_km_s =
      max(
        maximum_vector_norm([
          source.velocity_km_s,
          transformed.velocity_km_s,
          round_trip_state.velocity_km_s
        ]),
        abs(rate_rad_s) * position_scale_km
      )

    position_tolerance_km =
      max(
        @position_absolute_tolerance_km,
        @round_trip_relative_scale_factor * position_scale_km
      )

    velocity_tolerance_km_s =
      max(
        @velocity_absolute_tolerance_km_s,
        @round_trip_relative_scale_factor * velocity_scale_km_s
      )

    %{
      position_error_km: position_error_km,
      velocity_error_km_s: velocity_error_km_s,
      tolerance_model: :absolute_floor_plus_realized_scale,
      position_scale_km: position_scale_km,
      velocity_scale_km_s: velocity_scale_km_s,
      position_absolute_floor_km: @position_absolute_tolerance_km,
      velocity_absolute_floor_km_s: @velocity_absolute_tolerance_km_s,
      relative_scale_factor: @round_trip_relative_scale_factor,
      position_tolerance_km: position_tolerance_km,
      velocity_tolerance_km_s: velocity_tolerance_km_s,
      within_tolerance:
        position_error_km <= position_tolerance_km and
          velocity_error_km_s <= velocity_tolerance_km_s
    }
  end

  defp validate_round_trip(%{within_tolerance: true}), do: :ok

  defp validate_round_trip(round_trip),
    do: {:error, {:round_trip_tolerance_exceeded, round_trip}}

  defp frame_evidence(frame) do
    %{name: frame.name, center: frame.center, orientation: frame.orientation}
  end

  defp maximum_vector_norm(vectors) do
    Enum.reduce(vectors, 1.0, fn vector, maximum ->
      max(maximum, Vector3.norm(vector))
    end)
  end

  defp vector_components_status({x, y, z} = vector, maximum_magnitude) do
    cond do
      not Vector3.valid?(vector) ->
        :invalid

      number_in_symmetric_range?(x, maximum_magnitude) and
        number_in_symmetric_range?(y, maximum_magnitude) and
          number_in_symmetric_range?(z, maximum_magnitude) ->
        :within_range

      true ->
        :out_of_range
    end
  end

  defp vector_components_status(_vector, _maximum_magnitude), do: :invalid

  defp number_in_symmetric_range?(value, maximum_magnitude) when is_integer(value),
    do: value >= -maximum_magnitude and value <= maximum_magnitude

  defp number_in_symmetric_range?(value, maximum_magnitude) when is_float(value),
    do: value == value and value >= -maximum_magnitude and value <= maximum_magnitude

  defp number_in_symmetric_range?(_value, _maximum_magnitude), do: false

  defp positive_number?(value) when is_integer(value), do: value > 0
  defp positive_number?(value) when is_float(value), do: value == value and value > 0.0
  defp positive_number?(_value), do: false

  defp non_negative_number?(value) when is_integer(value), do: value >= 0
  defp non_negative_number?(value) when is_float(value), do: value == value and value >= 0.0
  defp non_negative_number?(_value), do: false
end
