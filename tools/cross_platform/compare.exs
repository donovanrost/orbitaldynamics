alias Orbital.Bench.Validation.Residuals
alias Orbital.Artifact.Encoding

[mode, dir] = System.argv()
true = mode in ~w(measure verify)
captures = for name <- ~w(mac arm64 amd64), do: Residuals.read(Path.join(dir, name <> ".json"))
result = Residuals.measure!(captures)

for capture <- captures, kind <- ~w(rollup model) do
  Residuals.verify!(kind, capture["reports"][kind], result)
end

pinned = Residuals.evidence()
changed = Enum.filter(~w(cases fixtures order basis), &(pinned[&1] != result[&1]))

clean_run =
  case Enum.map(~w(arm64 amd64), &result["platforms"][&1]["build_kind"]) do
    ["clean", "clean"] ->
      Map.new(result["platforms"], fn {name, platform} ->
        timing = Map.take(platform, ~w(build_kind build_s run_s))
        {name, Map.put(timing, "corpus", result["corpus"])}
      end)

    ["incremental", "incremental"] when changed == [] ->
      Map.fetch!(pinned, "clean_run")

    ["incremental", "incremental"] ->
      raise "validation measurements changed (#{Enum.join(changed, ", ")}), run a clean measurement before re-pinning"
  end

result = Map.put(result, "clean_run", clean_run)
File.write!(Path.join(dir, "residuals.json"), [Encoding.canonical_json(result), "\n"])
File.write!(Path.join(dir, "cross_platform_residuals.md"), Residuals.markdown(result))

if mode == "verify" do
  cond do
    changed != [] ->
      raise "validation measurements changed (#{Enum.join(changed, ", ")}), review #{dir}/residuals.json"

    pinned["corpus"] != result["corpus"] ->
      IO.puts(
        :stderr,
        "Measurements reproduced on a new source tree. Run tools/cross_platform/run measure to re-pin after review."
      )

      System.halt(2)

    true ->
      IO.puts("Validation measurements and source tree reproduced.")
  end
end
