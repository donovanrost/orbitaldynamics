# MIX_ENV=test mix run dev/acm/validate.exs CACHE
[cache] = System.argv()
dir = Path.join(System.tmp_dir!(), "acm-#{System.unique_integer([:positive])}")
File.mkdir_p!(dir)

try do
  examples = for name <- ~w(g6 g7 g8 g9 g12 exchange), do: {name, AcmExamples.message(name)}

  paths =
    for {name, m} <- [{"maximal", AcmExamples.maximal()} | examples] do
      {:ok, data} = Orbital.Ccsds.Acm.encode_to_iodata(m, format: :xml)
      path = Path.join(dir, name <> ".xml")
      File.write!(path, data)
      path
    end

  {_, 0} =
    System.cmd(
      "python3",
      ["dev/tdm_schemas/validate.py", "--master-version", "4.0.0", "--cache", cache | paths],
      into: IO.stream()
    )
after
  File.rm_rf!(dir)
end
