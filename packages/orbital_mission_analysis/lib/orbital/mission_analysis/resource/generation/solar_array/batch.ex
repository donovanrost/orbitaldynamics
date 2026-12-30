defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"solar"), 0)

  def points(_model, _samples, _nodes, _details), do: :erlang.nif_error(:nif_not_loaded)
end

defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Batch do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.{CachedEnvironment, FixedEnvironment}
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray.{Electrical, Native}
  alias Orbital.MissionAnalysis.Budget

  def supported?(s) do
    s.scene != nil and s.scene.environment_provider in [FixedEnvironment, CachedEnvironment] and
      s.coverage != nil and not s.unknown_panels and is_number(s.irradiance) and
      not is_map_key(s, :drives) and not is_map_key(s, :shadow) and
      if e = s[:electrical] do
        Enum.all?(e.channels, fn ch ->
          not is_map_key(ch, :direct) and Enum.all?(ch.strings, &(not is_map_key(&1, :outside)))
        end)
      else
        is_number(s.bus_efficiency) and s.input_limit != :null
      end
  end

  def model(s) do
    panels = for p <- s.panels, do: {p.normal, p.area * 1.0, (p.effective_area || 0) * 1.0}

    {s.scene.body.equatorial_radius_km * 1.0, number(s.solar_radius), s.irradiance * 1.0,
     number(s.reference_distance), panels, {(s.bus_efficiency || 1) * 1.0, number(s.input_limit)},
     electrical(s[:electrical])}
  end

  defp number(nil), do: nil
  defp number(x), do: x * 1.0
  defp electrical(nil), do: nil

  defp electrical(e) do
    c = e.cell

    channels =
      for ch <- e.channels do
        strings =
          for s <- ch.strings do
            groups = for {n, m} <- s.groups, do: {n, m * 1.0}

            {s.panel, s.count, groups, {s.harness * 1.0, s.block * 1.0, s.bypass * 1.0},
             Enum.find_index(e.nodes, &(&1 == s.node)), (s[:temperature] || 0) * 1.0}
          end

        {{ch.lo * 1.0, ch.hi * 1.0, ch.tracking * 1.0, ch.eff * 1.0},
         {ch.input * 1.0, ch.output * 1.0, ch.amps * 1.0}, strings}
      end

    {{c.b * 1.0, c.optical * 1.0, c.limit * 1.0}, {c.t * 1.0, c.min * 1.0, c.max * 1.0},
     {c.il * 1.0, c.voc * 1.0, c.a * 1.0, c.shunt * 1.0, c.rs * 1.0},
     {c.alpha * 1.0, c.beta * 1.0, c.reference * 1.0}, channels}
  end

  # Stop before any OTP validation failure. The scalar evaluator then emits
  # its original reason, including the precedence of overlapping failures.
  def pack(input, s) do
    state = input.spacecraft_state
    t = input.epoch_s
    {a, b} = s.coverage

    with true <-
           Map.get(input, :interval_start_s, t) >= a and Map.get(input, :interval_end_s, t) <= b,
         false <- is_map_key(s, :electrical) and Map.get(input, :full_resource_evidence, false),
         true <-
           t == Epoch.to_seconds(state.epoch) and
             Frame.compatible?(input.pointing.frame, state.frame),
         {:ok, env} <- SphericalScene.environment_at(s.scene, state) do
      {x, y, z} = state.position_km
      {u, v, w} = env.sun_direction

      {flag, {i, j, k}} =
        cond do
          is_map_key(env, :sun_position_km) ->
            {1, env.sun_position_km}

          s.solar_distance != nil ->
            {1, Orbital.Foundation.Vector3.scale(env.sun_direction, s.solar_distance)}

          true ->
            {0, {0, 0, 0}}
        end

      {q0, q1, q2, q3} = input.pointing.quaternion

      temps =
        if e = s[:electrical] do
          for node <- e.nodes, into: <<>> do
            value = get_in(input, [:solar_temperatures, node])
            <<if(is_number(value), do: value, else: -1)::float-native>>
          end
        else
          <<>>
        end

      <<t::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
        v::float-native, w::float-native, flag::float-native, i::float-native, j::float-native,
        k::float-native, q0::float-native, q1::float-native, q2::float-native, q3::float-native,
        temps::binary>>
    else
      _ -> nil
    end
  end

  def evaluate(inputs, s, scalar) do
    if supported?(s) and match?([_, _ | _], inputs) do
      model = model(s)

      inputs
      |> Stream.chunk_every(512)
      |> Enum.reduce_while([], fn chunk, acc ->
        packed =
          Enum.reduce_while(chunk, <<>>, fn input, bin ->
            case pack(input, s) do
              nil -> {:halt, bin}
              row -> {:cont, <<bin::binary, row::binary>>}
            end
          end)

        nodes = if e = s[:electrical], do: length(e.nodes), else: 0

        output =
          if byte_size(packed) >= 2 * (15 + nodes) * 8,
            do: run(model, packed, nodes, true),
            else: <<>>

        {acc, remaining} = unpack(output, s, chunk, acc)
        scalar_rows(remaining, scalar, acc)
      end)
      |> Enum.reverse()
    else
      {_, rows} = scalar_rows(inputs, scalar, [])
      Enum.reverse(rows)
    end
  end

  def run(model, packed, nodes, details) do
    Budget.count_stage("solar_generation_batch")
    Native.points(model, packed, nodes, details)
  end

  defp scalar_rows([], _, acc), do: {:cont, acc}

  defp scalar_rows([row | tail], scalar, acc) do
    case scalar.(row) do
      {:ok, _, _} = value -> scalar_rows(tail, scalar, [value | acc])
      stop -> {:halt, [stop | acc]}
    end
  end

  defp unpack(<<>>, _, remaining, acc), do: {acc, remaining}

  defp unpack(
         <<watts::float-native, total::float-native, fraction::float-native, regime::float-native,
           margin::float-native, x::float-native, y::float-native, z::float-native,
           rest::binary>>,
         s,
         [_ | tail],
         acc
       ) do
    {panels, rest} =
      Enum.map_reduce(s.panels, rest, fn p,
                                         <<i::float-native, j::float-native, k::float-native,
                                           cosine::float-native, incident::float-native,
                                           power::float-native, bin::binary>> ->
        row = %{
          "id" => p.id,
          "normal_inertial" => [i, j, k],
          "incidence_cosine" => cosine,
          "unshadowed_incident_w" => incident
        }

        row =
          cond do
            is_map_key(s, :electrical) -> row
            s.input_limit == nil -> Map.put(row, "generation_w", power)
            true -> Map.put(row, "array_terminal_w", power)
          end

        {row, bin}
      end)

    {watts, metrics, rest} =
      cond do
        e = s[:electrical] ->
          {channels, bin} =
            Enum.map_reduce(e.channels, rest, fn ch,
                                                 <<v::float-native, i::float-native, bin::binary>> ->
              voltage =
                cond do
                  v == ch.lo -> ch.lo
                  v == ch.hi -> ch.hi
                  true -> v
                end

              {Electrical.channel_row(ch, voltage, i), bin}
            end)

          {watts,
           %{"model" => "electrical_solar_array_v1", "bus_w" => watts, "channels" => channels},
           bin}

        s.input_limit == nil ->
          {watts, %{"model" => "body_fixed_solar_array_v1"}, rest}

        true ->
          accepted = min(total, s.input_limit)

          bus =
            if is_integer(accepted) and is_integer(s.bus_efficiency),
              do: accepted * s.bus_efficiency,
              else: watts

          {bus,
           %{
             "model" => "conditioned_solar_array_v2",
             "array_terminal_w" => total,
             "array_clipped_w" => total - accepted,
             "bus_w" => bus
           }, rest}
      end

    result =
      {:ok, watts,
       Map.merge(metrics, %{
         "spacecraft_sunlit" => fraction > 0,
         "visible_fraction" => fraction,
         "occultation_regime" => elem({"none", "umbra", "antumbra", "penumbra"}, trunc(regime)),
         "shadow_model" => s.shadow_model,
         "shadow_margin_km" => margin,
         "sun_direction_inertial" => [x, y, z],
         "panels" => panels
       })}

    unpack(rest, s, tail, [result | acc])
  end
end
