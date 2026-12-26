defmodule Orbital.Studies.Manifest.EclipseEphemeris do
  @moduledoc false
  alias Orbital.Astro.Environment.{AnalyticSun, AnalyticMoon, Ephemeris, EphemerisTime}
  alias Orbital.Foundation.Epoch

  @invalid {:error, {:invalid_field, "eclipse_ephemeris"}}
  def parse(nil, _, _, _), do: {:ok, []}

  def parse(spec, base, scenarios, leaps) when is_map(spec) do
    {analytic, spk} = Map.pop(spec, "analytic", [])
    bodies = Map.get(spk, "bodies", [])

    with true <- valid?(analytic, Map.has_key?(spec, "analytic")) and valid?(bodies, spk != %{}),
         true <- analytic ++ bodies != [] and Enum.all?(analytic, &(&1 not in bodies)),
         {:ok, kernel} <- kernel(spk, base),
         {:ok, window} <- span(scenarios, leaps) do
      Enum.reduce_while([sun: AnalyticSun, moon: AnalyticMoon], {:ok, []}, fn {key, mod},
                                                                              {:ok, acc} ->
        name = Atom.to_string(key)

        result =
          cond do
            name in analytic ->
              mod.prepare(window, outputs: :position)

            name in bodies ->
              Ephemeris.prepare(kernel, key, :earth, window, axes: :eci_j2000, outputs: :position)

            true ->
              :skip
          end

        case result do
          :skip -> {:cont, {:ok, acc}}
          {:ok, h} -> {:cont, {:ok, [{key, h} | acc]}}
          error -> {:halt, error}
        end
      end)
    else
      false -> @invalid
      e -> e
    end
  end

  def parse(_, _, _, _), do: @invalid

  defp valid?([], false), do: true
  defp valid?(names, true), do: names in [["sun"], ["moon"], ["moon", "sun"], ["sun", "moon"]]

  defp kernel(spec, _) when map_size(spec) == 0, do: {:ok, nil}

  defp kernel(%{"path" => path, "sha256" => sha, "bodies" => _} = spec, base)
       when map_size(spec) == 3 and is_binary(path) and path != "" and is_binary(sha) do
    if Regex.match?(~r/\A[a-f0-9]{64}\z/, sha),
      do: Ephemeris.load(Path.expand(path, base), expect_sha256: sha),
      else: @invalid
  end

  defp kernel(_, _), do: @invalid

  defp span(scenarios, leaps) do
    times =
      Enum.flat_map(scenarios, fn s ->
        epoch = s.initial_state.epoch

        for offset <- [0, s.duration_s],
            do: EphemerisTime.tdb(Epoch.to_seconds(epoch) + offset, epoch.scale, leaps)
      end)

    if times != [] and Enum.all?(times, &is_number/1) do
      {lo, hi} = Enum.min_max(times)
      {:ok, {Epoch.new!(lo, :tdb), Epoch.new!(hi, :tdb)}}
    else
      {:error, :invalid_ephemeris_epoch}
    end
  end
end
