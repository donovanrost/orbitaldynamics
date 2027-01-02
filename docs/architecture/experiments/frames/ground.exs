# Rebuild the two geometry cases through the existing ground composition API.
alias Orbital.Astro.EarthOrientation.Matrix
alias Orbital.Astro.FrameTransform.Prepared
alias Orbital.Foundation.{Quaternion, Vector3}
[file] = System.argv()
zero = {0.0, 0.0, 0.0}
theta = 2 * :math.pi() * (0.7790572732640 + 1.00273781191135448 * (-64.184 / 86400))
station = %Prepared{matrix: Matrix.rz(0), offset: {{6378, 0, 0}, {0, 0.001, 0}}}
spin = %Prepared{matrix: Matrix.rz(-theta), omega: {0, 0, -7.292115146706979e-5}}
mount = %Prepared{matrix: Matrix.rx(:math.pi() / 2), offset: {{0.002, 0.001, 0.003}, zero}}

bus = %Prepared{
  matrix: Matrix.rz(-:math.pi() / 2),
  omega: {0, 0, -0.03},
  offset: {{6800, -25, 90}, {0, 7.5, 0.2}}
}

cases = %{"station" => Prepared.compose(spin, station), "sensor" => Prepared.compose(bus, mount)}

sensor_axis =
  Quaternion.rotate(
    Quaternion.increment({0, 0, 90}),
    Quaternion.rotate(Quaternion.inverse(Quaternion.increment({90, 0, 0})), {0, 0, 1})
  )

true = Vector3.norm(Vector3.subtract(sensor_axis, {-1, 0, 0})) < 1.0e-13

rows =
  for "ground " <> line <- File.stream!(file) do
    [name | values] = String.split(line)
    [x, y, z, vx, vy, vz] = Enum.map(values, &String.to_float/1)
    transform = Map.fetch!(cases, name)
    {p, v} = Prepared.apply(transform, zero, zero)
    true = Vector3.norm(Vector3.subtract(p, {x, y, z})) < 1.0e-10
    true = Vector3.norm(Vector3.subtract(v, {vx, vy, vz})) < 1.0e-11
    {r, u} = Prepared.unapply(transform, {x, y, z}, {vx, vy, vz})
    true = Vector3.norm(r) < 1.0e-10 and Vector3.norm(u) < 1.0e-11
    name
  end

%{"station" => 3, "sensor" => 3} = Enum.frequencies(rows)
IO.puts("Ground forward, inverse and boresight checks passed")
