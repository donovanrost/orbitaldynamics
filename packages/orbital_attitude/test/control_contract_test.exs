defmodule Orbital.Attitude.ControlContractTest do
  use ExUnit.Case, async: true

  @tag timeout: 120_000
  test "portable control contract passes without registry access" do
    args = [
      "test",
      "--locked",
      "--offline",
      "--manifest-path",
      "native/control/Cargo.toml",
      "--target-dir",
      Path.join(Mix.Project.build_path(), "cargo/control")
    ]

    {output, status} = System.cmd("cargo", args, stderr_to_stdout: true)
    assert status == 0, output
  end
end
