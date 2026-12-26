defmodule Orbital.Workspace.IdentityAuditTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.{Fixture, IdentityAudit}

  @tag :tmp_dir
  test "checks package counts and rejects new application sites", %{tmp_dir: root} do
    sites = [{"demo/cache.ex", :cache, 1, "local cache"}]
    file = "packages/orbital_demo/lib/orbital/demo/cache.ex"
    Fixture.write!(root, [{file, ":erlang.phash2(value)"}])
    IdentityAudit.check!(root, sites)

    File.write!(Path.join(root, file), "\nReplayCache.digest(value)", [:append])
    assert_raise Mix.Error, ~r/cache.ex/, fn -> IdentityAudit.check!(root, sites) end

    File.write!(Path.join(root, file), ":erlang.phash2(value)")
    Fixture.write!(root, [{"apps/demo/lib/report.ex", ":erlang.term_to_binary(value)"}])
    assert_raise Mix.Error, ~r/report.ex/, fn -> IdentityAudit.check!(root, sites) end
  end
end
