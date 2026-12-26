alias Orbital.Bench.Validation.Residuals
alias Orbital.Artifact.Encoding

[dir] = System.argv()
captures = for name <- ~w(mac arm64 amd64), do: Residuals.read(Path.join(dir, name <> ".json"))
result = Residuals.measure!(captures)

for capture <- captures, kind <- ~w(rollup model) do
  Residuals.verify!(kind, capture["reports"][kind], result)
end

File.write!(Path.join(dir, "residuals.json"), [Encoding.canonical_json(result), "\n"])
File.write!(Path.join(dir, "cross_platform_residuals.md"), Residuals.markdown(result))

if System.fetch_env!("MODE") == "verify" do
  pinned = Residuals.evidence()

  for key <- ~w(corpus cases fixtures order basis) do
    unless pinned[key] == result[key], do: raise("changed #{key}, review #{dir}/residuals.json")
  end
end
