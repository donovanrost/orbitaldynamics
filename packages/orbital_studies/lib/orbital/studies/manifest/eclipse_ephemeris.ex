defmodule Orbital.Studies.Manifest.EclipseEphemeris do
  @moduledoc false
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime}
  alias Orbital.Foundation.Epoch

  def parse(nil, _, _, _), do: {:ok, []}

  def parse(%{"path" => path, "sha256" => sha, "bodies" => bodies} = spec, base, scenarios, leaps)
      when is_binary(path) and is_binary(sha) and is_list(bodies) do
    with true <- map_size(spec) == 3 and path != "" and Regex.match?(~r/\A[a-f0-9]{64}\z/, sha),
         true <- bodies != [] and Enum.uniq(bodies) == bodies and bodies -- ["sun", "moon"] == [],
         {:ok, k} <- Ephemeris.load(Path.expand(path, base), expect_sha256: sha),
         {:ok, window} <- span(scenarios, leaps) do
      Enum.reduce_while(bodies, {:ok, []}, fn name, {:ok, acc} ->
        key = if name == "sun", do: :sun, else: :moon

        case Ephemeris.prepare(k, key, :earth, window, axes: :eci_j2000, outputs: :position) do
          {:ok, h} -> {:cont, {:ok, [{key, h} | acc]}}
          error -> {:halt, error}
        end
      end)
    else
      false -> {:error, {:invalid_field, "eclipse_ephemeris"}}
      e -> e
    end
  end

  def parse(_, _, _, _), do: {:error, {:invalid_field, "eclipse_ephemeris"}}

  defp span(scenarios, leaps) do
    times =
      Enum.flat_map(scenarios, fn s ->
        epoch = s.initial_state.epoch

        for offset <- [0, s.duration_s],
            do: EphemerisTime.tdb(epoch.seconds_since_j2000 + offset, epoch.scale, leaps)
      end)

    if times != [] and Enum.all?(times, &is_number/1) do
      {lo, hi} = Enum.min_max(times)
      {:ok, {Epoch.new!(lo, :tdb), Epoch.new!(hi, :tdb)}}
    else
      {:error, :invalid_ephemeris_epoch}
    end
  end
end
