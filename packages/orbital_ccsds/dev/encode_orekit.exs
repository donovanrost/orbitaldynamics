root = Path.expand("../test/fixtures/orekit", __DIR__)

for {name, module} <- [
      {"g02", Orbital.Ccsds.Opm},
      {"g09", Orbital.Ccsds.Omm},
      {"g13", Orbital.Ccsds.Oem}
    ] do
  {:ok, msg} = module.decode(File.read!(Path.join([root, "generated", name <> ".kvn"])))

  for format <- [:kvn, :xml] do
    {:ok, bytes} = module.encode(msg, format: format)
    File.write!(Path.join([root, "encoded", "#{name}.#{format}"]), bytes)
  end
end

{:ok, tdm} = Orbital.Ccsds.Tdm.decode(File.read!(Path.join(root, "../tdm/exchange.kvn")))

for format <- [:kvn, :xml] do
  {:ok, bytes} = Orbital.Ccsds.Tdm.encode(tdm, format: format)
  File.write!(Path.join(root, "encoded/tdm.#{format}"), bytes)
end

{:ok, range_pass} = Orbital.Ccsds.Tdm.decode(File.read!(Path.join(root, "../tdm/e04.kvn")))

for format <- [:kvn, :xml] do
  {:ok, bytes} = Orbital.Ccsds.Tdm.encode(range_pass, version: "1.0", format: format)
  File.write!(Path.join(root, "encoded/tdm1.#{format}"), bytes)
end

for format <- [:kvn, :xml] do
  name = "ocm.#{format}"
  {:ok, msg} = Orbital.Ccsds.Ocm.decode(File.read!(Path.join(root, "generated/" <> name)))
  {:ok, bytes} = Orbital.Ccsds.Ocm.encode(msg, format: format)
  File.write!(Path.join(root, "encoded/" <> name), bytes)
end
