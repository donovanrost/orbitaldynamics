alias Orbital.Astro.MoonReference, as: R
alias Orbital.Astro.Environment.Ephemeris
{:ok, kernel} = Ephemeris.load(System.fetch_env!("DE440_KERNEL"))
IO.inspect(R.compare(kernel, R.full()), limit: :infinity)
IO.inspect(R.compare(kernel, R.excerpt()), limit: :infinity)
IO.inspect(R.effects(kernel))
IO.inspect(R.sun_fit(R.full()), label: "Sun fit max (m, mm/s)")
