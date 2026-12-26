# GP position errors against precise navigation orbits

**Replay only.** Of 70 population and age combinations, three supported a
default. With a newer element set, BeiDou-3 MEO supports signed day −7
and station-kept BeiDou GEO supports −7 and −6. Nothing here verifies a
forward prediction. The original low polar rule has separate evidence.

| Population | Eligible | Matched fit / verification | Axes inside / below / above | Verified days |
|---|---:|---:|---:|---|
| GPS MEO | 31 | 31 / 31 | 29 / 0 / 13 | none |
| Galileo MEO | 26 | 24 / 23 | 0 / 0 / 42 | none |
| GLONASS MEO | 24 | 21 / 21 | 1 / 41 / 0 | none |
| BeiDou-3 MEO | 24 | 24 / 24 | 4 / 38 / 0 | −7 |
| BeiDou-2 and BeiDou-3 GEO | 8 | 7 / 7 | 37 / 5 / 0 | −7, −6 |

[Daily results](verification.md) give the sample counts, component RMS,
95% intervals and held-out values for every bin. The 42 comparisons per
population share elements and epochs. They are correlated. In particular,
a single verified age provides no evidence for its neighbours.

**Changes across periods matter.** GLONASS and BeiDou MEO show a step
between May and June 2023. Day +1 radial RMS by element month in km was

| Population | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| GLONASS | 0.890 | 0.883 | 0.705 | 0.150 | 0.201 | 0.195 | 0.152 | 0.159 | 0.141 |
| BeiDou MEO | 0.849 | 0.840 | 0.668 | 0.185 | 0.233 | 0.221 | 0.187 | 0.190 | 0.168 |

March and November are partial. The fit sigmas, including BeiDou MEO −7,
average two error regimes. A small rotation preserves radius and affects
the nearly aligned radial residual only weakly, so realistic UT1 or pole
errors are implausible explanations. The archive checks below also argue
against systematic TLE reconstruction error in the sampled files. The
cause remains undetermined, and no direct BeiDou MEO capture was available.

Galileo had larger errors on all axes in verification, with a
single satellite accounting for over 98% of radial mean square on day −7.
GEO cross-track RMS has broad intervals. One satellite contributed 78.4%
of the fit mean square on day −6. Removing that satellite leaves just
0.502 of the original cross-track RMS on day −6 and 0.543 on day −7,
close to the 0.5 rejection boundary. On day −7 verification gave 9.86 km
against 30.12 km in the fit, still inside the wide 3.85–58.55 km interval.
Treat the seven-satellite GEO estimates
with particular caution. They give no general calibration for GEO.

[Full statistics](statistics.json) include fit and verification bias,
absolute p95 and p99, maximum single-satellite MSE share, confidence bounds,
support, rejection decisions and candidate envelopes. The monthly diagnostic
uses the element epoch in March through November 2023, including partial
months, on days −1, +1, +3 and +7. Each month gives the same equal-satellite
RMS and contributing satellite count. It has no role in acceptance.

## Data and method

The fit covers 2023-03-17 through 2023-11-16 (35 weeks). Verification covers
2023-12-15 through 2024-02-22 (10 weeks). Both dates are inclusive in GPS
time, and both endpoints of each comparison must fall in the same period.
These windows were chosen for archive availability before computing errors.
The 28-day gap avoids overlapping propagation windows. The short verification
period does not cover a full annual cycle or demonstrate stability across
solar cycles. Mean observed F10.7 was 154.71 and 166.54 sfu respectively
(maxima 218.5 and 208.3). Mean daily Ap was 10.79 and 6.03 (maxima 73 and 33).

* The [population map](population.json) maps PRN to population, SVN and
  NORAD number. We joined IGS metadata identifier and PRN records with one
  continuous assignment spanning both periods, excluded eccentric Galileo
  E14/E18, and selected BeiDou-3 MEO and BeiDou GEO separately. C61, E20,
  E22, R06, R10 and R23 lacked matched truth in both periods. E01 also lacked
  verification matches. No inclined geosynchronous or quasi-zenith orbit was
  included. These are actively tracked navigation populations. Transferring
  the estimates to other payloads, debris, rocket bodies or supplemental GP
  fits is unverified. The runtime checks elements and age only.
* We checked both 69-column lines, NORAD number and checksums, with zero
  failures. Repeated NORAD, epoch and set-number keys must have identical
  lines. Distinct sets less than one second apart remain (1,320 adjacent
  pairs in fit and 453 in verification). There were 28,350 and 8,485 distinct
  in-period sets. The longest gaps including window edges were 10.559 days
  (E36) and 8.224 days (R10). We did not fill gaps. The archive gives no
  assurance that every release was captured.
* We sampled the precise orbits every 30 minutes at native SP3 epochs,
  omitting duplicate next-day midnight, absent or predicted positions.
  ESA0MGNFIN final orbits supplied MEO and GBM0MGXRAP rapid precise orbits
  supplied GEO. Both products covered every day. No sampled matched
  position carried a prediction or manoeuvre flag. Unflagged manoeuvres,
  stale fits and tails remain. No clipping was applied.
* GFZ rapid GEO was checked separately against available Wuhan WUM0MGXFIN
  finals on 49 dates (the zero-satellite 2024-01-01 file contributed no
  samples). The RMS differences in radial, in-track and cross-track metres
  were 0.42, 1.85, 0.20 over 7,056 fit samples and 0.31, 2.59, 0.23 over
  2,448 verification samples. This measures inter-centre agreement. The
  check uses the GFZ orbital plane from adjacent five-minute positions
  rotated to TEME, sampled every 30 minutes starting at 00:05 GPS time.
  Wuhan positions never enter the calibration.
* We treat IGS20 and the ESA ITRF label as terrestrial ITRF realizations,
  neglecting small realization differences. The precise positions use the
  [satellite centre of mass](https://files.igs.org/pub/resource/pubs/UsingIGSProductsVer21.pdf#page=10).
  No broadcast antenna phase-centre correction is applied. The
  [ORB header comment](https://acc.igs.org/sp3-comments.html) concerns the
  Earth origin. GPS time was converted to UTC with the library leap table
  (18 seconds difference throughout). The library rotates terrestrial
  positions to TEME of date with observed IERS 20 C04 polar motion and UT1,
  GMST82 and no s′, following [Vallado et al., Appendix C](https://celestrak.org/publications/AIAA/2006-6753/).
* For all distinct GP sets, Orbital.Sgp4.Batch propagates in TEME with
  WGS-72 to every grid point within seven days. GP minus precise position
  is projected on the GP radial unit vector, orbit normal along position
  cross velocity, and in-track direction normal cross radial, reported as
  R, T, N. Negative ages round down, positive ages round up and zero maps
  to +1. The 22,593,776 matched positions include repeated use of the same
  truth epochs. Fit envelopes use contributing elements only. Both
  Brouwer-recovered apsides must fit. We round the hull out to 1 km,
  0.0001 eccentricity and 0.1 degree and pad by 10 km, 0.0001 and 0.1 degree.

## Archive fidelity

We compared two 69-byte lines at matching NORAD number, epoch and set
number against twelve [Internet Archive](https://web.archive.org/) captures
of CelesTrak files from March 2023 to January 2024. This separate check
includes every GPS, Galileo and GLONASS set in those group captures and
all eight eligible BeiDou GEOs in each of two general GEO captures. Extra
queries include dates outside the calibration periods. The [manifest](sha256.txt)
gives exact URLs and hashes. See `archive_fidelity` in [statistics.json](statistics.json)
for each capture.

Of 292 pairs, 237 were byte-identical, 55 differed and none were absent.
In 54 differences only the revolution number and checksum differed, with
no effect on propagation. One BeiDou GEO set (44231, April 21 capture)
had different orbital elements. Propagating both versions with WGS-72
(sgp4 2.27) gave 8.2 m separation at epoch and at most 27.9 m sampled
every 30 minutes from −7 to +7 days. No archive record was replaced.
These sparse checks cannot establish fidelity for every epoch or system.

## Verification and limitations

We average squared errors within satellite and then equally across satellites,
taking the square root per axis. Bias uses the same weighting. Absolute
percentiles pool samples. The diagonal position model uses RMS including
bias as sigma. It cannot represent correlations, mean offsets or the tails.

The percentile interval uses 2,000 crossed bootstrap replicates per bin.
Each samples satellites and seven-day element-epoch blocks independently
with replacement, using the same drawn weeks for all sampled satellites.
Empty satellite draws carry no weight. The seed is 20230317 plus 100 times
the zero-based alphabetical population index plus signed day. The endpoints
are the 2.5th and 97.5th percentiles. These are marginal confidence intervals
for fit RMS. Requiring all three verification RMS values inside them is a
conservative check, with no guarantee of 95% predictive coverage.

MEO requires at least 12 eligible satellites. Both periods require at least
eight contributing satellites (three for GEO), 200 distinct contributing
sets and eight occupied weeks per bin. No bin was refitted on verification.
The original support and interval tests passed for GPS −1, BeiDou MEO −7
and all GEO bins except −1 and −2.

**Additional stability check.** After inspecting the initial GPS result we
added a rejection-only test. Dropping any one fit satellite must leave each
axis RMS within a factor of two. GPS −1 had fit in-track RMS 153.4 km against
2.12 km in verification. The broad interval admitted both. A few G02 sets
already had large errors near epoch around an orbital drift in April 2023.
Inflated uncertainty can dilute collision probability. The check withheld
GPS −1 and ten GEO bins. It rescued no failures. A different estimator,
prediction interval or manoeuvre policy needs a fresh verification period.

## Offline replay

From the orbital_sgp4 package with the repository toolchain, curl and
Python 3.12, run the following. The acquisition step uses anonymous HTTPS
and FTP and reuses existing files. Allow about 2 GB outside the repository.
Only the first command accesses orbit archives.

```sh
cache="$HOME/.cache/orbital/gp_calibration"
python3 -B dev/calibration/sources.py "$cache"
uv run --python 3.12 --with numpy==2.2.6 python -B dev/calibration/calibrate.py "$cache"
```

The [manifest](sha256.txt) pins compressed SP3 bytes and complete archive
responses. For evolving feeds it pins the selected SINEX identity map,
2023–2024 C04 rows with header, and 2023–2024 space weather rows. The
calibrator checks the expected file list, URLs and SHA-256 before use.
Upstream changes or unavailable mirrors require the original cache for
exact replay. The pipeline rebuilds the map, statistics, verification table
and [bundled rule](../../../orbital_astro/priv/gp_rtn_rms.json) from
the checked inputs and [published polar values](polar.json).

## Sources and use

* US Space Force general perturbations via CelesTrak and the ETH Zurich Space
  Geodesy [Satellite Database](https://satdb.ethz.ch/about/) and [API](https://satdb.ethz.ch/api-documentation/).
  The [ETH copyright notice](https://ethz.ch/login/en/footer/disclaimer-copyright.html)
  limits copying. Use the cache locally for scientific analysis. No ETH content
  is redistributed here. See the [CelesTrak usage policy](https://celestrak.org/usage-policy.php)
  and [Space-Track attribution terms](https://www.space-track.org/documentation).
  The [historical request service](https://celestrak.org/NORAD/archives/request.php)
  offers email delivery but is outside the replay workflow.
* We acknowledge the International GNSS Service, ESA, GFZ, Wuhan University
  and contributing stations for [MGEX products](https://igs.org/mgex/data-products/)
  and [satellite metadata](https://files.igs.org/pub/station/general/igs_satellite_metadata.snx).
  Use and cite according to the [IGS terms](https://igs.org/wp-content/uploads/2020/09/IGS-Data-and-Product-Disclaimer-and-Terms-of-Use-200805.pdf).
  See the [SP3-d format](https://files.igs.org/pub/data/format/sp3d.pdf).
* [IERS Earth Orientation Centre, Paris Observatory](https://hpiers.obspm.fr/iers/eop/eopc04/eopc04.1962-now)
  supplied C04. [GFZ space weather](https://kp.gfz.de/app/files/Kp_ap_Ap_SN_F107_since_1932.txt)
  supplies Ap and Canadian F10.7 observations under CC BY 4.0. See
  [Matzka et al. (2021)](https://doi.org/10.1029/2020SW002641) and
  [Tapping (2013)](https://doi.org/10.1002/swe.20064).
