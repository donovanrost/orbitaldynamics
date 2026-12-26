# Earth-orbit tracking paths

Run `./generate.sh` with Docker. The generator verifies the dependency lock
from the adjacent ITRF/EOP baseline. Its Earth orientation, UTC and WGS-84
conventions match the station measurements suite. Regenerate offline checks
from orbital_artifact with `mix orbital.dataset.seal --check /absolute/bundle/path`.

The CSV uses SI units and starts at 2024-04-12T12:00:00 UTC. Rows are

* `iono` — elevation (rad), mapping and group delay at 50 TECU and 2.1 GHz
  from the 450 km single-layer Orekit model. The comparison accounts for
  Orekit rounding the plasma coefficient to 40.3.
* `path` — path number (1, 2, 3), forward flag, tag offset, up and down
  durations, full length, EME2000 tag position and velocity, and six local
  length derivatives by centred differences (150 m and 100 m/s steps).
  Receive tags use Range or BistaticRange. Forward tags use the adjustable
  receiver solver on each leg. The receiver is at 32°, −118° and the separate
  transmitter at 35°, −113°, both at 300 m.
* `carrier` — path number, forward flag, slope (Hz/s), instantaneous and
  60 s mean received Hz, and the two derivatives of the mean with respect
  to endpoint lengths. Multiply each by its local path Jacobian. The carrier
  starts at 7.2 GHz at zero offset, with coherent ratio 880/749 on reflected
  paths. A five-point stencil on solved light time gives the instantaneous
  frequency. The mean uses the exact linear-ramp integral between events.
