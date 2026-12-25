# Run under MIX_ENV=test to include the shared example builders.
alias Orbital.Ccsds.Ocm
[cache | opts] = System.argv()

dir =
  Path.join(System.tmp_dir!(), "ocm-" <> Integer.to_string(System.unique_integer([:positive])))

File.mkdir_p!(dir)

try do
  examples =
    for i <- [15, 16, 17, 18, 19, 20, 22] do
      {:ok, msg} = Ocm.decode(OcmExamples.repaired(i))
      {"g#{i}", msg}
    end

  paths =
    for {name, msg} <- [{"maximal", OcmMaximal.message()} | examples] do
      {:ok, data} = Ocm.encode_to_iodata(msg, format: :xml)
      path = Path.join(dir, name <> ".xml")
      File.write!(path, data)
      path
    end

  args =
    [
      "dev/tdm_schemas/validate.py",
      "--master-version",
      "3.0.0",
      "--master-version",
      "4.0.0",
      "--cache",
      cache
    ] ++ opts ++ paths

  {_, 0} = System.cmd("python3", args, into: IO.stream())
after
  File.rm_rf!(dir)
end
