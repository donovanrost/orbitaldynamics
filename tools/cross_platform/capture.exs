alias Orbital.Bench.Validation.{DeterministicReferenceFixtureReport, Residuals}
alias Orbital.Evidence.{ExternalTruth.OrekitLeoCase, ModelReport}
alias Orbital.Artifact.Catalog

[mode, output] = System.argv()
true = mode in ~w(measure verify)

{elapsed, reports} =
  :timer.tc(fn ->
    rollup = DeterministicReferenceFixtureReport.build()

    {:ok, model} =
      ModelReport.Sources.generate(Orbital.Assurance.ModelValidation.registry(), rollup)

    {:ok, native} = OrekitLeoCase.verify()
    {:ok, summary} = ModelReport.FixtureSummary.from_native(native)
    true = Enum.any?(model["sources"], fn {_, source} -> source["artifact"] == summary end)
    reports = %{"rollup" => rollup, "model" => model, "native" => native}

    for {_, report} <- reports do
      {:ok, _} = Catalog.validate(report)
      "pass" = report["status"]
    end

    if mode == "verify" do
      Residuals.verify!("rollup", rollup)
      Residuals.verify!("model", model)
    end

    reports
  end)

command = fn name, args ->
  {result, 0} = System.cmd(name, args)
  String.trim(result)
end

system =
  case :os.type() do
    {:unix, :darwin} ->
      %{"os" => "macOS " <> command.("sw_vers", ["-productVersion"]), "libc" => "libSystem"}

    {:unix, :linux} ->
      diagnostics = command.("ld.so", ["--list-diagnostics"])

      %{
        "os" => "Linux",
        "init_executable" => File.read_link!("/proc/1/exe"),
        "libc" => command.("getconf", ["GNU_LIBC_VERSION"]),
        "cpu" =>
          File.read!("/proc/cpuinfo")
          |> String.split("\n")
          |> Enum.filter(&String.starts_with?(&1, ["Features", "flags", "model name"]))
          |> Enum.uniq(),
        "loader" =>
          String.split(diagnostics, "\n")
          |> Enum.filter(
            &String.starts_with?(&1, ["x86.cpu_features.", "aarch64.", "dl_hwcap", "dl_platform"])
          ),
        "images" =>
          File.read!("../../tools/cross_platform/Dockerfile")
          |> String.split("\n")
          |> Enum.filter(&String.starts_with?(&1, "FROM "))
      }
  end

platform =
  Map.merge(system, %{
    "arch" => to_string(:erlang.system_info(:system_architecture)),
    "otp" =>
      File.read!(Path.join([:code.root_dir(), "releases", System.otp_release(), "OTP_VERSION"]))
      |> String.trim(),
    "erts" => to_string(:erlang.system_info(:version)),
    "elixir" => System.version(),
    "rust" => command.("rustc", ["--version"]),
    "build_kind" => System.get_env("BUILD_KIND", "incremental"),
    "build_s" => String.to_integer(System.fetch_env!("BUILD_SECONDS")),
    "run_s" => elapsed / 1_000_000
  })

IO.inspect(Map.take(platform, ~w(os arch build_s run_s)))

File.write!(
  output,
  JSON.encode!(%{corpus: System.fetch_env!("CORPUS"), platform: platform, reports: reports})
)
