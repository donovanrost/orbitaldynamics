# Applying cross-platform validation checks

See the [measured residuals](cross_platform_residuals.md) for the calibration runs.

**Time partitions.** Keep motion commands on their relative clock. A positive
cruise of one binary64 step near 5 s can collapse to a single instant when added
to a mission epoch near 820 million seconds. Such a command occupies no resource
interval. Compare adjacent mission epochs exactly and check pose continuity
across the instant. A tolerance on all joins would also hide real gaps.

**Replay identity.** Compare complete serial and parallel reports on the same
build. A content digest still binds an artifact to its exact inputs, including
asset order. A fixed digest from a different math build cannot distinguish a
last-bit geometry difference from a scheduling change. Keep independent checks
of discrete outcomes and work charges.

**Encounter fits.** The [reference parabola fit](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Utils/TimeParabolaFit.m#L60-L95)
selects the three lowest objective values, expanding only on rank loss. In one
full-rank encounter the two closest times differ by 2.275 microseconds. On Linux
arm64 the fitted width differed from the independent reference by 0.0231%.
For that case the [usage test](../packages/orbital_conjunction/test/pc3d_test.exs)
checks width separately through the unsaturated duration fraction, then removes
its common factor from the proxy and log ratio. The violation flags, refinement
level and absolute indicator checks still apply.

**Loopback workers.** A VM that starts distribution dynamically needs a running
port mapper. The integration test starts it on loopback before starting the node,
so a clean runner does not need a previous distributed session.
