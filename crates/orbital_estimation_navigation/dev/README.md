# Independent navigation evidence

Run from the navigation crate with Python 3.12.16 and a provisioned uv cache.
The workspace itself needs neither Python nor a registry cache. The first
command rewrites the two small CSV files, then checks release Rust dense
expansions against the reference SVD. The second streams paired trials.
The last requires arm64 Darwin with developer tools.

```sh
uv run --offline --no-project --python 3.12.16 --with mpmath==1.4.1 python -B dev/oracle.py
uv run --offline --no-project --python 3.12.16 python -B dev/trials.py
python3 dev/audit.py
```

The drift CSV groups a prior (state, packed L, dense R) and each prefix
(presence, fix, expected state and L, singular values and left singular
vectors of P). The gravity CSV has one row per start (initial state, 300 s
state and STM, 60 s observation, expected posterior state and L). Matrices
are row-major. CSV numbers round to binary64 at export. The independent
[Taylor method](https://web.ma.utexas.edu/users/mzou/taylor/taylor.pdf)
uses normalized time and a three-term tail check. Decimal working precision
does not imply that many correct digits at the truncation point.

See the [host comparisons](../../../packages/orbital_estimation/docs/navigation_step.md#host-experiment)
for thresholds, numerical results, ground replay and limitations.

Regenerate the [synchronous query references](../../../packages/orbital_estimation/docs/navigation_derivatives.md)
with the following command. Each group starts at zero and contains the
model, elapsed nanoseconds and four triples (r, v, a and jerk).

```sh
uv run --offline --no-project --python 3.12.16 --with mpmath==1.4.1 python -B dev/kinematics.py
```
