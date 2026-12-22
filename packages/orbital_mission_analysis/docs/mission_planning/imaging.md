# Planning a frame image

The [imager plugin](../../../orbital_imager/README.md) tracks one target
throughout a collection and readout interval. One booking delivers one
rectangular frame. The duration includes transfer to the recorder. It says
nothing about shutter exposure. A line scanner would need a different pointing
law and along-track sampling model.

## Reference camera

The [Simera Sense TriScape100 specifications](https://simera-sense.com/products/triscape100/)
give a 580 mm focal length, 5.5 µm pitch, 4096 × 3072 global-shutter detector,
10-bit Bayer samples, 2.75 W idle, 6.75 W imaging and 1.26 kg nominal mass.
The [component layer](../../../orbital_mission_reference/priv/imaging/catalog/records/camera.json)
transcribes these inputs. The [design](../../../orbital_mission_reference/priv/imaging/design.json)
pins the optical and mass bindings and supplies synthetic pointing limits
and a compression ratio of one. The example uses the camera payload from
this assembly on an existing synthetic bus. It keeps the bus mass assumption.

For square pixel pitch p, focal length f and axis length N pixels, the
pinhole field angle is 2 atan(Np/(2f)). The reference fields are 2.225° by
1.669° to rounding. At 500 km nadir the model gives 4.7414 m per pixel and
19.421 km across the frame, consistent with the rounded published 4.75 m
and 19.4 km. Each Bayer photosite records one sample. Red and blue each
repeat every two pixels along either axis. Green occupies the other two
sites in each 2 × 2 tile. Reported GSD is the
photosite spacing, before colour reconstruction.

## Geometry and limitations

For background see Larson and Wertz, *Space Mission Analysis and Design*,
third edition, §§5.2 and 9.5, and Wertz, Everett and Puschell,
*Space Mission Engineering, The New SMAD*, Microcosm Press, 2011, §§8.3–8.4. The following local projection uses the scene ellipsoid.

Let ρ be slant range and ε the spacecraft elevation above the target's
geodetic tangent plane. In the plane normal to the line of sight a pixel
at frame centre spans ρp/f. The cross-range axis lies in both planes.
Projecting the orthogonal ground axis onto the image plane shortens it by
sin ε. Inverting this projection gives the larger centre scale
ρp/(f sin ε). The optional maximum GSD applies to this larger value.
These are principal scales, independent of detector roll. They do not bound
edge pixels, optical resolution, pointing error, smear or atmospheric effects.

Nominal swath is ρ times the detector width divided by f. The centred disk
test compares the requested diameter with the smaller nominal dimension.
It ignores changes in range across the field. Each full field angle is limited
to 10°. The frame must lie inside the apparent limb of the sphere inscribed
in the ellipsoid. For polar radius b, spacecraft radius r and boresight
off-nadir angle η, the available angle is asin(b/r) − η. This must exceed
the field half-diagonal atan(p √(columns² + rows²)/(2f)). The angular
triangle inequality then puts every detector ray inside the limb at any
roll. Every such ray intersects the ellipsoid. This conservative check needs
only a radius and an inverse sine per evaluation. It does not model terrain. Minimum elevation
uses the stricter site and request masks. The Sun test uses the target normal.
Off-nadir is the angle between the boresight and the negative spacecraft
position vector. A request can tighten the spacecraft limit. Height is
ellipsoidal, including negative heights. Horizon dip, topography and
refraction are excluded. The tracking rate is a sampled secant.

The [independent Python calculation](../../../orbital_imager/test/fixtures/geometry.py)
uses the WGS 84 ellipsoid, a fixed Sun along the first coordinate axis,
three geodetic locations and seven elevations at 500 km geodetic altitude. It intersects the rays at
eight edge and corner points and at half-pixel offsets about the centre.
Tests compare those finite differences within 0.000001 m and look angles
within 0.000002°. Changing from geocentric to geodetic spacecraft nadir
changed the angle by up to 0.179° on this grid.

For the equatorial examples below, the detector width runs across the
incidence plane. The last two columns give the excess of the exact
edge-to-edge chord over nominal width and of the nearest of the eight
sampled boundary points over nominal disk radius, respectively. The
second comparison measures conservatism on these rays. It cannot certify
a disk at arbitrary roll or on terrain.

| Off-nadir | Elevation | Width excess | Sampled radius excess |
|---:|---:|---:|---:|
| 0° | 90° | 0.0015% | 0.0009% |
| 13.89° | 75° | 0.0016% | 3.11% |
| 27.62° | 60° | 0.0019% | 14.46% |
| 40.97° | 45° | 0.0029% | 33.34% |
| 53.43° | 30° | 0.0054% | 33.34% |
| 63.61° | 15° | 0.0161% | 33.36% |
| 65.98° | 10° | 0.0288% | 33.39% |

The [limb fixture](../../../orbital_imager/test/fixtures/limb.csv) rolls a
diagonal towards the meridional limb and intersects all four corner rays
at latitudes 0° and 65° N. At both sites one ray misses at 5° and 8°
elevation. The check rejects all four such cases and accepts both sites
at 10° and 15°. The sphere understates meridional clearance by 0.116° to
0.469° on this grid. It also rejects three frames whose four tested rays
hit, at 8.5° at both sites and 9° at the equator. The example's 45°
off-nadir limit excludes these grazing views independently.

## Scheduling and resources

Use `request.value` for priority. The optional helper multiplies priority
by the caller's clear-sky probability. The probability threshold is a
separate hard constraint. Neither the scheduler nor the model estimates
cloud cover.

The recorder receives columns × rows × bits per sample divided by the
assumed compression ratio. A raw frame is 125,829,120 bits. A ten-second
booking adds 12,582,912 bit/s. A resumed segment retains the original rate.
The recorder checks input bandwidth and capacity and drains only during
allocated downlinks, subject to read, mode and contact limits. This is a
fluid transfer approximation without packet overhead or file priorities.
Supply bus-only power and generation rates. Each installed camera adds
2.75 W continuously and another 4 W during its own booking. Declared
static budgets are independent. Choose a different resource key for a
quota that should coexist with dynamic replay.

The refined screen first intersects the geodetic horizon spans. Over each
remaining block it bounds daylight by the motion of the Sun direction
and elevation by the spacecraft position ball. For position centre c,
line vector l from ground to c and radius d, an upper bound on the
off-nadir dot product numerator is c·l + d(|c| + |l| + d). Lower bounds
on the two lengths are max(0, |c| − d) and max(0, |l| − d). Uncertain
blocks proceed to the ordinary scalar search. The imager never accepts a
booking from a coarse bound alone.

## Run the example

From `packages/orbital_mission_reference` run

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_imaging.exs
```

The script uses the first 16 mixed-design spacecraft, 256 deterministic
sites from −0.5 to 5 km height, one day of daylight demand, four workers
and four synthetic five-minute playback allocations per spacecraft.
Append `--assets 64 --targets 256` to repeat the study at 64 spacecraft.
The untimed horizon diagnostic uses the same admission budget and bounded
time blocks as the planner so it can reconstruct the larger grid.
The five-second path mesh checks the Sun axis. The ten-second resource
mesh limits the cost of integrating a full day and splits at phase and
contact boundaries. Constant recorder rates integrate exactly within
those intervals. Solar generation still depends on cadence. A regression
replays a single target at one-second path cadence as a local check.
These meshes are example choices without a continuous-time guarantee.

To exercise the optional platform kernels, append `--platform-nif PATH
--prepare-nif PATH` with the two
extensionless library paths from the [fleet guide](refined_fleet_scaling.md).
Run each configuration in a fresh VM. Native contacts and J2 preparation run without any reflector library.
The combined battery and recorder retain scalar resource callbacks.

### Example results

On an Apple M1 Pro the four-worker planner booked 232 ten-second frames.
Playback delivered all 29,192,355,840 bits, with zero storage loss and
nothing left on board. The path, resource and planning verdicts were all
supported. Of the other opportunities, 1,882 fell outside the shared-demand
route, 27 exhausted a static budget and 51 had no feasible start on the
planning grid. Each spacecraft had 48 observation tokens in addition to
its dynamic resources.

The refined horizon index excluded 111 of 4,096 pairs. The imager's block
bounds excluded another 2,212, leaving 1,773 for search. The separate
sampled-pair screen does not run in refined discovery. The report counted
9,332,528 opportunity evaluations, 14,977 attitude evaluations, 5,690
path-rule evaluations and 4,978,556 resource evaluations.

| Platform libraries | Discovery | Endpoint verification | Scheduling | Final resources | Total |
|---|---:|---:|---:|---:|---:|
| Loaded | 14.81 s | 0.080 s | 85.38 s | 12.87 s | 100.76 s |
| Unloaded | 15.62 s | 0.080 s | 85.67 s | 12.92 s | 101.86 s |

Final resource replay is part of scheduling. The total covers the planner
call, excluding input construction and the separate horizon count. These
single runs establish feasibility on this machine. Schedules, decisions,
verdicts and evaluation counts matched. The only report difference was
`evidence_replay.native_prepared_assets` (16 versus 0). The benchmark
keeps the original report hash and also prints the hash obtained by
changing just this count to the other configuration's value.

All 24 unserved targets were at 58°–70° N and lacked sufficient daylight.
The maximum Earth-fixed Sun declination on a 30 s grid was −22.932°.
Allowing another 0.064° for Sun and Earth motion to the nearest sample,
even the best longitude at 58° N reaches at most 9.132° elevation. The
request requires 10°. The other 232 targets each received one image.
Thus no additional target went unserved because of the horizon, off-nadir
limit, demand allocation or scheduling conflicts.

The example has ample playback and recorder capacity. It demonstrates
volume accounting without storage pressure. The [recorder test](../../../orbital_imager/test/imaging_test.exs)
fills the recorder, rejects the next frame and releases space by playback.
The [planner test](../../../orbital_mission_reference/test/imaging_study_test.exs)
starts full and checks the same booking without and with an earlier contact.
