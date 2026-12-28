# Static gravity comparison

Run `mix run dev/static_gravity_fixture.exs --write` from the Astro package
to regenerate `static.txt` with the reference Elixir evaluator. Each row
holds input degree, order, body-fixed x, y and z in km, then hexadecimal
binary64 words in big-endian display order. The first three words are
acceleration. The remaining eight hold acceleration from the partials
layout followed by xx, xy, xz, yy and yz. These output bits are distinct
from the native-endian prepared tables.
