Code.require_file("optical_support.exs", __DIR__)

IO.inspect(System.schedulers_online(), label: "schedulers")
general = "general" in System.argv()
m = OpticalBench.timed("prepare", fn -> OpticalBench.model(general) end)
unless "day" in System.argv(), do: OpticalBench.year(m, general)
unless "year" in System.argv(), do: OpticalBench.fleet(m, general)
