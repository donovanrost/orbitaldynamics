Code.require_file("crosslink_support.exs", __DIR__)
alias Orbital.Events.Crosslink, as: C
alias CrosslinkExample, as: E
fleet = E.fleet()
{_, _, env} = sky = E.sky(1, 10)
# Each spacecraft sees the same sky table. Pass positions and measured arc
# angles to a separate visible-surface sweep.
path = Path.join(System.tmp_dir!(), "limb-#{System.pid()}")

try do
  {_, 0} =
    System.cmd("rustc", ["--edition=2021", "-O", Path.join(__DIR__, "surface.rs"), "-o", path])

  File.open!(path <> ".bin", [:write, :binary], fn io ->
    IO.binwrite(io, env)

    for {i, j} <- E.neighbors() do
      a = fleet[i]
      b = fleet[j]

      r =
        C.scan(E.model(), a, b, sky,
          columns: [
            :a_limb_rad,
            :b_limb_rad,
            :a_sunlit_earth_rad,
            :b_sunlit_earth_rad,
            :clearance_km
          ]
        )

      IO.binwrite(io, [
        elem(a, 0),
        elem(b, 0),
        r.columns.a_limb_rad,
        r.columns.b_limb_rad,
        r.columns.a_sunlit_earth_rad,
        r.columns.b_sunlit_earth_rad,
        r.columns.clearance_km
      ])
    end
  end)

  {result, 0} = System.cmd(path, [path <> ".bin"])
  IO.puts(result)
after
  File.rm(path)
  File.rm(path <> ".bin")
end
