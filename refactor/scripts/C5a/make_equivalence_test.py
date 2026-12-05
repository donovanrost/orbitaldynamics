#!/usr/bin/env python3 -I
"""Emits a package's contract-equivalence test.

    python3 -I make_equivalence_test.py <out.exs> <TestModule> <rel-depth> <name>=<Spec> ...

`rel-depth` is the number of `..` from the test file's directory to the package `test/` dir.
Fixtures: <package>/test/fixtures/equivalence/<name>.json (old outcomes) and <name>.artifacts.json.
"""
import sys
out, mod, depth = sys.argv[1], sys.argv[2], int(sys.argv[3])
pairs = [a.split("=", 1) for a in sys.argv[4:]]
rel = "/".join([".."] * depth)
items = ",\n        ".join('{"%s", %s}' % (n, s) for n, s in pairs)
src = '''defmodule %(mod)s do
  @moduledoc """
  Spec validators against the recorded outcomes of the hand-written validators they replaced
  (C5a). The corpus is the recorded base artifacts plus generated mutations; tightening is
  allowed for mutations only, and every base artifact the old validator accepted must stay
  valid. See `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence

  @fixtures Path.expand("%(rel)s/fixtures/equivalence", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  for {name, spec} <- [
        %(items)s
      ] do
    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)

      artifacts =
        @fixtures |> Path.join("#{name}.artifacts.json") |> File.read!() |> JSON.decode!()

      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "base artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end

    test "#{name}: accepted real artifacts validate through the catalogue" do
      name = unquote(name)

      artifacts =
        @fixtures |> Path.join("#{name}.artifacts.json") |> File.read!() |> JSON.decode!()

      valid = Enum.filter(artifacts, &(unquote(spec).issues(&1, "$") == []))
      assert valid != []
      for artifact <- valid, do: assert_valid_artifact(artifact, contract: name)
    end
  end
end
''' % dict(mod=mod, rel=rel, items=items)
open(out, "w").write(src)
