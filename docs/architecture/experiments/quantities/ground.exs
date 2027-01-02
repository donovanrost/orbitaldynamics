# Run against the existing test build, without changing the binding.
alias Orbital.Resources.Native
alias Orbital.Resources.ResourceProjection.Ordered
[dir] = System.argv()
initial = {103.0, 100.0, nil, 9.0, 10.0}
read = fn name -> File.read!(Path.join(dir, name)) end

for n <- [0, 1, 256, 257] do
  steps =
    for i <- 0..(n - 1)//1 do
      %{produced: (i + 1) / 100, offered: (i + 2) / 137, delta: (i - 128) / 97}
    end

  pack = fn ->
    for s <- steps, into: <<>> do
      <<s.produced::float-native, s.offered::float-native, s.delta::float-native>>
    end
  end

  input = pack.()
  ^input = read.("#{n}.in")
  {rows, total} = Ordered.project(initial, steps)
  true = length(rows) == n
  {out, ^total, nil} = Native.project_dirty(initial, input)
  expected = <<out::binary, total::float-native>>
  ^expected = read.("#{n}.out")

  if n <= 256 do
    {^out, ^total, nil} = Native.project(initial, input)
  else
    try do
      Native.project(initial, input)
      raise "oversized normal call accepted"
    rescue
      ArgumentError -> :ok
    end
  end

  if n >= 256 do
    for {label, op} <- [{"pack", pack}, {"ordered", fn -> Ordered.project(initial, steps) end}] do
      samples =
        for _ <- 1..9 do
          {us, :ok} = :timer.tc(fn -> Enum.each(1..200, fn _ -> op.() end) end)
          us / 200
        end

      IO.puts("#{n} ground #{label} median #{Enum.at(Enum.sort(samples), 4)} us/batch")
    end
  end
end

prefix = read.("prefix.out")
{^prefix, nil, 1} = Native.project(initial, read.("prefix.in"))
104 = byte_size(prefix)
{^prefix, nil, 1} = Native.project_dirty(initial, read.("prefix.in"))
IO.puts("Ground byte comparison and failure prefix passed")
