"""Run from the navigation crate. Supply evaluator truth and paired receiver draws."""
from os import environ
from pathlib import Path
from struct import pack
from subprocess import check_output, run
from sys import path
from tempfile import TemporaryDirectory

path.insert(0, str(Path("dev").resolve()))
from taylor import advance, arc, derivatives

with TemporaryDirectory() as tmp:
    inputs = Path(tmp) / "queries.bin"
    with inputs.open("wb") as out:
        state = arc[0]
        for second in range(1801):
            out.write(pack("<12d", *state, *derivatives(state)))
            state = advance(state, seconds=1)
        for row in arc:
            out.write(pack("<6d", *row))
        out.write(check_output(["elixir", "-e", """
        :io.setopts(:standard_io, encoding: :latin1)
        for i <- 1..1000 do
          :rand.seed(:exsss, {4127, 7919, i})
          IO.binwrite(for _ <- 1..186, into: <<>>, do: <<:rand.normal()::float-little>>)
        end
        """]))
    run(["cargo", "test", "--release", "--locked", "--offline", "-p",
         "orbital_bench_observation", "--test", "guidance", "receiver_study",
         "--", "--ignored", "--nocapture"], check=True,
        env={**environ, "QUERY_INPUTS": str(inputs)})
