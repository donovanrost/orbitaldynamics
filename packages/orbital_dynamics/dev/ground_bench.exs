Code.require_file("ground_support.exs", __DIR__)
[k, days, step] = Enum.map(System.argv(), &String.to_integer/1)
GroundBench.year(k, days, step)
