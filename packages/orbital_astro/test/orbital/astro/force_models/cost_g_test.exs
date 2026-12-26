defmodule Orbital.Astro.ForceModels.CostGTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  @moduletag timeout: 300_000
  alias Orbital.Astro.{EarthOrientation.Matrix, Environment.Ephemeris, Tides.Arguments}
  alias Orbital.Astro.ForceModels.GravityField.{Admittance, Native, Solid, TideTable, Tides}
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: K
  alias Orbital.Foundation.{Epoch, Vector3, TimeScale}
  @mu 398_600.4415
  @radius 6378.1363
  @gps (54650 - 51544.5) * 86400

  defp path(name), do: Path.join(System.fetch_env!("COST_G"), name)
  defp read(name), do: File.read!(path(name))

  defp rows(name) do
    read(name <> ".txt")
    |> String.split("\n", trim: true)
    |> Enum.take(-2880)
    |> Enum.take_every(30)
    |> Enum.map(fn line -> String.split(line) |> tl() |> Enum.map(&String.to_float/1) end)
  end

  defp load_love do
    for line <- File.stream!(path("Load_Love2_CM.txt")),
        not String.starts_with?(line, "#"),
        [id, _, _, k] <- [String.split(line)],
        into: %{},
        do: {String.to_integer(id), String.to_float(String.replace(k, "D", "E"))}
  end

  defp ocean(name, n) do
    file = "oceanTide_" <> name <> ".potential.iers.txt"

    {matrix, cols} =
      case name do
        "EOT11a" ->
          {"admittance.linear.txt",
           Regex.scan(~r/'([0-9]{3}\.[0-9]{3})'/, read("mainWithAdmittance.m"),
             capture: :all_but_first
           )
           |> List.flatten()}

        "FES2014b" ->
          {"fes2014b_admittance_linear_linear.txt",
           String.split(read("admittanceTides.txt"), "\n", parts: 2)
           |> List.last()
           |> String.split()}
      end

    ids =
      File.stream!(path(file))
      |> Stream.drop(3)
      |> Stream.map(&binary_part(&1, 0, 7))
      |> Enum.uniq()

    {:ok, a} = Admittance.parse(read(matrix), ids, cols)
    {:ok, t} = TideTable.load(path(file), :ocean, degree: n, admittance: a)
    {w, _} = Admittance.prepare(:none, a.majors)
    major = %{t | weights: w}

    if name == "EOT11a" do
      i = Enum.find_index(ids, &(&1 == "255.555"))

      {linear, _} = Admittance.prepare(:iers, a.majors)

      single = %{
        t
        | blocks: [Enum.at(t.blocks, i)],
          weights: [{Enum.at(a.majors, i), [{0, 1.0}]}]
      }

      [
        {"10oceanTide_eot11a_M2", single},
        {"10oceanTide_eot11a_18major", major},
        {"10oceanTide_eot11a_with256Admittance", t},
        {:majors_only, major},
        {:table_6_7, %{t | weights: linear}}
      ]
    else
      [{"11oceanTide_fes2014b_34major", major}, {"11oceanTide_fes2014b_with361Admittance", t}]
    end
  end

  defp samples do
    {:ok, k} = Ephemeris.load(System.fetch_env!("DE440_KERNEL"))
    window = {Epoch.new!(@gps, :tt), Epoch.new!(@gps + 86500, :tt)}

    sources =
      for {key, gm} <- [sun: 1.32712442076e11, moon: 4902.801056] do
        {:ok, h} = Ephemeris.prepare(k, key, :earth, window, outputs: :position)
        {h, gm}
      end

    data =
      Enum.map(
        [
          "00orbit_itrf",
          "01earthRotation_rotaryMatrix",
          "01earthRotation_interpolatedEOP",
          "90doodsonArguments"
        ],
        &rows/1
      )

    for {{[x, y, z | _], rotation, [xp, yp, _, dut | _], angles}, i} <-
          Enum.with_index(Enum.zip(data)) do
      matrix = rotation |> Enum.chunk_every(3) |> Enum.map(&List.to_tuple/1) |> List.to_tuple()
      gps = @gps + 900 * i
      tt = gps + 51.184
      {xs, ys} = Arguments.secular_pole(tt)
      w = {xp * 648_000 / :math.pi() - xs, ys - yp * 648_000 / :math.pi()}
      args = Arguments.at(:conventional, tt, gps - 14 + dut)
      {doodson, delaunay} = Enum.split(angles, 6)

      injected = %{
        args
        | doodson: List.to_tuple(doodson),
          delaunay: List.to_tuple(delaunay),
          theta: hd(doodson) + Enum.at(doodson, 1)
      }

      bodies =
        for {h, gm} <- sources,
            do: {Matrix.rotate(matrix, Ephemeris.position(h, TimeScale.tt_to_tdb(tt))), gm}

      {Vector3.scale({x, y, z}, 0.001), Matrix.transpose(matrix), w, bodies,
       %{own: args, injected: injected}}
    end
  end

  defp inputs(:solid, args, _, bodies), do: {Solid.terms(bodies, @radius, @mu, 0.0, args), []}
  defp inputs(:pole, _, w, _), do: {%{{2, 1} => Solid.pole(w)}, []}
  defp inputs(%{weights: nil} = t, _, w, _), do: {%{}, [{t, w}]}
  defp inputs(t, args, _, _), do: {%{}, [{t, args}]}
  defp rms(values), do: :math.sqrt(Enum.sum(Enum.map(values, &(&1 * &1))) / length(values))

  if !System.get_env("COST_G") or !System.get_env("DE440_KERNEL") do
    @tag skip: "requires COST_G and DE440_KERNEL"
  end

  test "independent ICRF accelerations over one day" do
    unless Native.available?(),
      do: :ok = Native.load("native/gravity_field/target/release/liborbital_gravity_field")

    samples = samples()

    {:ok, d} =
      TideTable.load(path("desaiscopolecoef.txt"), :desai, degree: 180, load_love: load_love())

    cases =
      [{"04solidEarthTide", :solid}, {"05poleTide", :pole}, {"06oceanPoleTide", d}] ++
        ocean("EOT11a", 120) ++ ocean("FES2014b", 180)

    for {name, model} <- cases do
      n = if is_atom(model), do: 4, else: model.description.degree
      base = K.prepare(%{}, n, n, @radius, @mu, :acceleration) |> Native.pack()
      t = %{degree: n, order: n, base: base, mu: @mu}
      target = if is_atom(name), do: "10oceanTide_eot11a_with256Admittance", else: name
      refs = rows(target <> "_icrf")
      assert length(refs) == 96

      for source <- [:injected, :own] do
        errors =
          for {{r, mt, w, bodies, args}, ref} <- Enum.zip(samples, refs) do
            kernel = Tides.native_node(t, inputs(model, args[source], w, bodies), :acceleration)
            a = Matrix.rotate(mt, Native.acceleration(kernel, r)) |> Vector3.scale(1000)
            truth = List.to_tuple(ref)
            e = Vector3.norm(Vector3.subtract(a, truth))
            {e, e / Vector3.norm(truth)}
          end

        {abs, rel} = Enum.unzip(errors)
        IO.inspect({name, source, rms(abs), Enum.max(abs), rms(rel), Enum.max(rel)}, width: 180)

        {rms_limit, worst_limit} =
          case {model, source} do
            _ when name == :majors_only -> {0.152, 0.70}
            _ when name == :table_6_7 -> {0.0153, 0.054}
            {:solid, :injected} -> {7.0e-9, 1.0e-8}
            {:solid, :own} -> {2.1e-6, 2.5e-6}
            {:pole, _} -> {4.0e-8, 1.4e-7}
            {%{weights: nil}, _} -> {1.9e-7, 4.0e-7}
            {_, :injected} -> {3.2e-5, 2.3e-4}
            {_, :own} -> {1.2e-4, 5.0e-4}
          end

        assert rms(rel) < rms_limit
        assert Enum.max(rel) < worst_limit
      end
    end
  end
end
