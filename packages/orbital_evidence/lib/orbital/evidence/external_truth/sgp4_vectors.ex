defmodule Orbital.Evidence.ExternalTruth.Sgp4Vectors do
  @moduledoc "Compare SGP4 against published TEME states and independent PyERFA rotations."
  alias Orbital.Evidence.TrajectoryComparison, as: Comparison
  alias Orbital.OrbitData.Tle
  alias Orbital.Sgp4
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Astro.EarthOrientation.Parameters
  @packages Path.expand("../../../../..", __DIR__)
  @tle Path.join(@packages, "orbital_orbit_data/test/fixtures/tle")
  @sgp4 Path.join(@packages, "orbital_sgp4")
  @inputs %{
    "SGP4-VER.TLE" => Path.join(@tle, "SGP4-VER.TLE"),
    "tcppver.out" => Path.join(@tle, "tcppver.out"),
    "frames.json" => Path.join(@sgp4, "test/fixtures/frames.json"),
    "frames.py" => Path.join(@sgp4, "dev/frames.py"),
    "SGP4.cpp" => Path.join(@sgp4, "native/vallado/SGP4.cpp")
  }
  def compare do
    inputs = Map.new(@inputs, fn {key, path} -> {key, File.read!(path)} end)

    hashes =
      Map.new(inputs, fn {key, data} ->
        {key, Base.encode16(:crypto.hash(:sha256, data), case: :lower)}
      end)

    elements =
      Tle.decode_many(inputs["SGP4-VER.TLE"], checksum: :record, trailing: :keep)
      |> Enum.map(fn {:ok, r} -> r.elements end)

    blocks = Regex.split(~r/^\s*\d+ xx\s*$/m, inputs["tcppver.out"], trim: true)

    teme =
      for {{e, block}, idx} <- Enum.zip(elements, blocks) |> Enum.with_index(),
          e.catalog_number != 33334 do
        {:ok, m} = Sgp4.init(e)

        pairs =
          for line <- String.split(block, "\n", trim: true) do
            [t | ref] =
              line
              |> String.split()
              |> Enum.take(7)
              |> Enum.map(fn f ->
                {n, _} = Float.parse(f)
                n
              end)

            {:ok, {r, v}} = Sgp4.propagate(m, t)
            {t * 60, ref, Tuple.to_list(r) ++ Tuple.to_list(v)}
          end

        summary(
          "teme.#{e.catalog_number}.#{idx}",
          e,
          "TEME",
          pairs,
          if(idx == 32, do: 2.0e-4, else: 1.0e-5),
          1.0e-6
        )
      end

    frames = JSON.decode!(inputs["frames.json"])

    {:ok, p} =
      Parameters.new(
        Map.new(Parameters.fields(), fn k -> {k, Map.fetch!(frames["eop"], Atom.to_string(k))} end)
      )

    framed =
      for {idx, rows} <- Enum.sort(Enum.group_by(frames["rows"], & &1["index"])),
          frame <- [Frame.gcrf(), Frame.itrf()] do
        e = Enum.at(elements, idx)
        {:ok, m} = Sgp4.init(e)

        pairs =
          for row <- rows do
            t = row["minutes"] * 60
            {:ok, s} = Sgp4.state_at(m, Epoch.shift(e.epoch, t), frame: frame, policy: p)

            {t, row[Atom.to_string(frame.name)],
             Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)}
          end

        summary(
          "#{frame.name}.#{e.catalog_number}",
          e,
          String.upcase(Atom.to_string(frame.name)),
          pairs,
          2.0e-5,
          2.0e-6
        )
      end

    identity = %{
      "manifest_sha256" => hashes["SGP4-VER.TLE"],
      "source_sha256" => hashes["SGP4.cpp"],
      "reference_sha256" => hashes["tcppver.out"]
    }

    tool = %{
      "name" => "Vallado verification output and PyERFA",
      "version" => "python-sgp4 2.25 / PyERFA 2.0.1.5",
      "source_files" => hashes
    }

    {:ok, Comparison.report(identity, tool, teme ++ framed)}
  end

  defp summary(id, e, frame, pairs, rbound, vbound) do
    coordinates =
      Comparison.coordinates(
        frame,
        "UTC",
        "Element epoch #{e.epoch.seconds_since_j2000} s from J2000"
      )

    series = fn col ->
      %{
        coordinates: coordinates,
        rows:
          Enum.map(Enum.sort_by(Enum.uniq(pairs), &elem(&1, 0)), fn pair ->
            {r, v} = pair |> elem(col) |> Enum.map(&(&1 * 1000.0)) |> Enum.split(3)
            {elem(pair, 0), r, v}
          end)
      }
    end

    policy =
      Comparison.policy(
        "Printed component precision, with conditioning allowance for the extended arc and transformed states.",
        %{"position_component" => rbound, "velocity_component" => vbound}
      )

    build = Sgp4.build_info()

    run = %{
      "gravity" => "WGS-72",
      "mode" => "improved",
      "compiler" => build.compiler,
      "flags" => build.flags,
      "source" => build.source
    }

    {:ok, summary} = Comparison.compare(id, series.(1), series.(2), run, policy)
    summary
  end
end
