# Run from the pre-change checkout: mix run refactor/scripts/C7/dump_fixtures.exs OUT_DIR
# Writes one JSON file per ReferenceFixtures group (id => fixture).
Code.require_file(Path.join(__DIR__, "pretty_json.exs"))
[out] = System.argv()
File.mkdir_p!(out)

groups =
  for {mod, _} <- :code.all_loaded() ++ Enum.map(Application.spec(:orbital_dynamics, :modules), &{&1, nil}),
      name = Atom.to_string(mod),
      String.starts_with?(name, "Elixir.OrbitalDynamics.Validation.ReferenceFixtures."),
      Code.ensure_loaded?(mod) and function_exported?(mod, :all, 0),
      uniq: true,
      do: mod

all = OrbitalDynamics.Validation.reference_fixtures()

total =
  for mod <- Enum.sort(groups), reduce: %{} do
    acc ->
      fx = mod.all()
      file = mod |> Module.split() |> List.last() |> Macro.underscore()
      body = C7.PrettyJson.encode(fx)
      File.write!(Path.join(out, file <> ".json"), body)
      back = body |> JSON.decode!()
      if back != fx, do: IO.puts("BAD #{file}")
      Map.merge(acc, fx)
  end

IO.puts("total==all: #{total == all} #{map_size(total)} #{map_size(all)}")
IO.puts("groups=#{length(groups)} fixtures=#{map_size(total)}")
