defmodule Orbital.Astro.Trajectory do
  @moduledoc """
  Immutable Cartesian trajectory shared by native discovery, sampling and replay.
  The handle borrows native-endian binaries. UTC epochs are seconds since
  J2000 and inertial position and velocity use km and km/s. Keep the handle
  local to the VM. It is neither a portable artifact nor a NIF resource.

  Construction checks UTC and TAI day order, Sun and anchor times and anchor
  spacing. Private kernels reuse the Sun and anchor checks on these immutable
  binaries. Never pass a forged or reconstructed handle.
  """
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.Environment.{CachedEnvironment, PackedTimeline}
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.Frame

  @enforce_keys [:environment, :anchors, :step, :reconstruction]
  defstruct @enforce_keys
  @opaque t :: %__MODULE__{}

  @doc "Return nil when the scene or one-step anchor grid is unsupported."
  def prepare(scene, anchors, step, model \\ :zonal)

  def prepare(
        %{environment_provider: CachedEnvironment, time_scale: :utc, body: body} = scene,
        anchors,
        step,
        model
      )
      when is_number(step) and step > 0 and model in [:zonal, :cubic] do
    with {:ok, environment} <- environment(scene.environment_config),
         rows when byte_size(rows) >= 112 <- pack(anchors, step) do
      %__MODULE__{
        environment: environment,
        anchors: rows,
        step: step * 1.0,
        reconstruction: reconstruction(body, model)
      }
    else
      _ -> nil
    end
  end

  def prepare(_, _, _, _), do: nil

  @doc false
  def reconstruction(_, :cubic), do: {1, 0.0, 0.0}

  def reconstruction(body, :zonal) do
    {mu, zonal} = Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2)
    {0, mu, zonal}
  end

  @doc false
  def handle(%__MODULE__{} = t), do: {t.environment, t.anchors, t.step, t.reconstruction}

  defp environment(dataset) do
    key = {__MODULE__, :environment}
    packer = &pack_environment/1

    case Process.get(key) do
      {^packer, ^dataset, result} ->
        result

      _ ->
        result = packer.(dataset)
        Process.put(key, {packer, dataset, result})
        result
    end
  end

  defp pack_environment(dataset) do
    with {:ok,
          {<<first::float-native, last::float-native, step::float-native, bias::binary-size(72),
             tides::binary>> =
             h, c, s, d}} <- PackedTimeline.pack(dataset),
         true <- first <= last and step > 0 and finite?(bias) and valid_tides?(tides),
         true <- byte_size(c) in 144..2_400_000 and rem(byte_size(c), 24) == 0 and finite?(c),
         true <- byte_size(s) in 64..3_200_000 and ordered_sun?(s, nil),
         true <- byte_size(d) in 80..8_000_000 and Series.ordered_days?(d) and finite?(d) do
      {:ok, {1, h, c, s, d}}
    else
      _ -> :unsupported
    end
  end

  defp valid_tides?(<<>>), do: true

  defp valid_tides?(<<_::float-native, h::float-native, data::binary>>),
    do:
      h > 0 and byte_size(data) in 144..2_400_000 and rem(byte_size(data), 24) == 0 and
        finite?(data)

  defp valid_tides?(_), do: false

  defp finite?(<<>>), do: true
  defp finite?(<<_::float-native, rest::binary>>), do: finite?(rest)
  defp finite?(_), do: false

  defp ordered_sun?(<<>>, _), do: true

  defp ordered_sun?(rows, previous) do
    case rows do
      <<t::float-native, fields::binary-size(24), rest::binary>>
      when is_nil(previous) or t > previous ->
        finite?(fields) and ordered_sun?(rest, t)

      _ ->
        false
    end
  end

  defp pack(rows, step) when is_binary(rows) do
    # Contact search and battery replay can alternate on the same member.
    key = {__MODULE__, :validated_anchors}
    validator = &valid_gaps?/3

    case Process.get(key) do
      {^validator, ^rows, ^step} ->
        rows

      _ ->
        if byte_size(rows) <= 5_600_000 and validator.(rows, nil, step) do
          Process.put(key, {validator, rows, step})
          rows
        else
          <<>>
        end
    end
  end

  defp pack(anchors, step) do
    # A rounded anchor gap longer than step may require two RK4 steps.
    # Never use the one-step kernel on such a table.
    inertial = Frame.earth_inertial_j2000()

    {rows, _} =
      Enum.reduce_while(anchors, {<<>>, nil}, fn
        %{
          epoch: %{scale: :utc} = epoch,
          frame: frame,
          position_km: {x, y, z},
          velocity_km_s: {u, v, w}
        },
        {rows, previous} ->
          t = Orbital.Foundation.Epoch.to_seconds(epoch)

          if Frame.compatible?(frame, inertial) and
               (is_nil(previous) or (t > previous and t - previous <= step)) and
               byte_size(rows) < 5_600_000 do
            {:cont,
             {<<rows::binary, t::float-native, x::float-native, y::float-native, z::float-native,
                u::float-native, v::float-native, w::float-native>>, t}}
          else
            {:halt, {<<>>, nil}}
          end

        _, _ ->
          {:halt, {<<>>, nil}}
      end)

    rows
  end

  defp valid_gaps?(<<>>, _, _), do: true

  defp valid_gaps?(<<t::float-native, fields::binary-size(48), rest::binary>>, previous, step)
       when is_nil(previous) or (t > previous and t - previous <= step),
       do: finite?(fields) and valid_gaps?(rest, t, step)

  defp valid_gaps?(_, _, _), do: false
end
