"""Run the production reference planner on one fleet with a ten-minute deadline."""

from collections import Counter
import argparse
import hashlib
import json
import os
import platform
import re
from pathlib import Path
import resource
import signal
import statistics
import sys
import subprocess
import tempfile
import time


def revisions(root):
    def output(*args):
        try:
            return subprocess.check_output(args, cwd=root, text=True,
                                           stderr=subprocess.DEVNULL).strip()
        except (OSError, subprocess.CalledProcessError):
            return None

    cpu = platform.processor()
    if sys.platform == "darwin":
        cpu = output("sysctl", "-n", "machdep.cpu.brand_string") or cpu
    elif Path("/proc/cpuinfo").is_file():
        model = re.search(r"^model name\s*:\s*(.+)$", Path("/proc/cpuinfo").read_text(), re.M)
        if model:
            cpu = model[1]
    lock = (root / "packages/orbital_propagators_nx/mix.lock").read_text()
    exla = re.search(r'"exla": \{:hex, :exla, "([^"]+)"', lock)
    return {
        "git_revision": output("git", "rev-parse", "HEAD"),
        "tracked_changes": bool(output("git", "status", "--porcelain", "--untracked-files=no")),
        "os": platform.platform(), "cpu_model": cpu,
        "logical_cpus": os.cpu_count(),
        "physical_cpus": output("sysctl", "-n", "hw.physicalcpu") if sys.platform == "darwin" else None,
        "elixir_otp": output("elixir", "--version"), "rustc_on_path": output("rustc", "--version"),
        "exla_locked": exla[1] if exla else None,
    }


def published_service(path, site_by_request, demand, timeout=600):
    """Audit the checked logical report after the timed planner process exits."""
    directory = Path(__file__).resolve().parents[2] / "orbital_mission_reference"
    decisions = Counter()
    choices = hashlib.sha256()
    with tempfile.TemporaryDirectory(prefix="fleet-audit-") as scratch:
        skips = Path(scratch) / "skips.jsonl"
        audit = json.loads(subprocess.check_output(
            ["mix", "run", "--no-compile", "../orbital_bench/dev/audit_published_fleet.exs",
             str(path.resolve()), str(skips)],
            cwd=directory, env={**os.environ, "MIX_ENV": "prod"}, timeout=timeout,
        ))
        statuses = audit["statuses"]
        bookings = audit["bookings"]
        for choice in audit["choices"]:
            decisions[choice["reason"]] += 1
            choices.update(json.dumps(choice, sort_keys=True).encode() + b"\n")
        with skips.open("rb") as stream:
            for line in stream:
                row = json.loads(line)
                choice = {"asset_id": row["asset_id"], "request_id": row["request_id"],
                          "opportunity_id": row["id"], "resource_ids": [], "attempts": [],
                          "reason": "outside_shared_demand_route"}
                decisions[choice["reason"]] += 1
                choices.update(json.dumps(choice, sort_keys=True).encode() + b"\n")
    verified = [row for row in bookings if all(
        verdict.get(row["asset_id"]) == "supported" for verdict in statuses.values()
    )]
    delivered = {}
    if len(verified) != len(bookings):
        raise ValueError("unsupported booked spacecraft")
    for row in verified:
        site = site_by_request[row["request_id"].removesuffix("-wrap")]
        delivered.setdefault(site, set()).add((row["starts_at_s"], row["ends_at_s"]))
    credit = sum(audit["credit"].values())
    if demand is not None:
        expected = sum(min(sum(b-a for a,b in spans), demand) for spans in delivered.values())
        if credit != expected:
            raise ValueError("site credit disagrees with booked spans")
    return {
        "coverage": audit.get("coverage"),
        "truncations": audit["truncations"],
        "site_bytes": audit["site_bytes"],
        "activity_bytes": audit["activity_bytes"],
        "booking_lengths_s": [r["ends_at_s"] - r["starts_at_s"] for r in bookings],
        "verified_bookings": len(verified),
        "asset_verdicts": {part: dict(Counter(rows.values())) for part, rows in statuses.items()},
        "decision_reasons": dict(decisions),
        "decision_outcomes_sha256": choices.hexdigest(),
        "asset_verdicts_sha256": hashlib.sha256(json.dumps(statuses, sort_keys=True).encode()).hexdigest(),
        "credited_s": credit,
        "set_sizes": audit["sets"],
        "site_search": audit["site_search"],
        "peak_quantiles": statistics.quantiles(audit["peaks"], n=10) if len(audit["peaks"]) > 1 else [],
        "physics_sha256": audit["physics_sha256"],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    profiles = parser.add_mutually_exclusive_group()
    profiles.add_argument("--profile")
    profiles.add_argument("--profile-mix")
    parser.add_argument("--luminous-efficacy", type=float)
    parser.add_argument("--best-effort", action="store_true")
    parser.add_argument("--coverage-target", type=float)
    parser.add_argument("--coverage-interval")
    parser.add_argument("--shell-radius-km", type=float)
    parser.add_argument("--max-gap-s", type=int)
    parser.add_argument("--max-shortfall-s", type=int)
    parser.add_argument("--handover-overlap-s", type=int)
    parser.add_argument("--coverage-screen", action="store_true")
    parser.add_argument("--site-target", type=float)
    parser.add_argument("--journal", type=Path, help="append global fleet progress to a JSONL file")
    parser.add_argument("--availability", choices=["twilight", "twilight-wide", "all-day"])
    parser.add_argument("--keep-out-detours", action="store_true")
    parser.add_argument("--tracking-arrays", action="store_true")
    parser.add_argument("--array-shading", action="store_true")
    parser.add_argument("--array-channel", choices=["mppt", "det_bus", "battery_bus"])
    parser.add_argument("--circuit", action="store_true")
    parser.add_argument("--circuit-parallel", type=int, default=4)
    parser.add_argument("--thermal", choices=["single", "network"])
    parser.add_argument("--wheels", choices=["battery", "resource", "timing"])
    parser.add_argument("--design", choices=["illumination", "mixed"], default="illumination")
    parser.add_argument("assets", type=int)
    parser.add_argument("--admission", type=Path, help="JSON Admission envelope")
    parser.add_argument("--assembled-output", type=Path, help="measure whole-report JSON serialization and write")
    parser.add_argument("--plain-report", action="store_true", help="write uncompressed final report records")
    parser.add_argument("--no-standby-bounds", action="store_true")
    parser.add_argument("--park-dwell", type=int)
    parser.add_argument("--no-idle-horizon-bounds", action="store_true")
    parser.add_argument("--no-idle-battery-bounds", action="store_true",
                        help="sample idle batteries at every configured cadence")
    parser.add_argument("--publication-only", action="store_true",
                        help="finish after closing the report, skipping in-memory benchmark reconstruction")
    parser.add_argument("--partitioned-report", action="store_true",
                        help="use the report stream path as a new directory of per-asset gzip files")
    parser.add_argument("--prepare-nif", type=Path)
    parser.add_argument("--platform-nif", type=Path)
    parser.add_argument("--report-stream", type=Path, help="write a final report stream and verify its digests")
    parser.add_argument("--requests-per-site", type=int, default=1)
    parser.add_argument("--verification-budget", type=int, help="attitude, path and resource evaluation ceiling for each model family")
    parser.add_argument("--rss-limit-mib", type=int, help="child VM RSS ceiling, sampled every second")
    parser.add_argument("--sites", type=int, default=2000)
    parser.add_argument("--duration-s", type=int, default=86400)
    parser.add_argument("--spacecraft-grid-budget", type=int)
    parser.add_argument("--coordinator-name", help="long BEAM node name for this benchmark")
    parser.add_argument("--discovery-node", action="append", default=[], help="worker node, repeatable")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--timeout-s", type=int, default=600)
    parser.add_argument("--demand-seconds", type=int)
    parser.add_argument("--reduced-demand", action="store_true", help="activate two adjacent sites in each group of sixteen")
    parser.add_argument("--illumination-nif", type=Path)
    parser.add_argument("--anchor-step-s", type=int)
    parser.add_argument("--coarse-scan-s", type=int, choices=range(15, 31))
    parser.add_argument("--time-blocks", action="store_true")
    parser.add_argument("--elixir-points", action="store_true", help="use reference point geometry with the native interval classifier")
    parser.add_argument("--combine-workers", action="store_true")
    parser.add_argument("--profile-discovery", action="store_true")
    parser.add_argument("--interval-shadow", action="store_true")
    parser.add_argument("--certified-interiors", action="store_true")
    parser.add_argument("--no-route-screens", action="store_true")
    parser.add_argument("--no-battery-checkpoints", action="store_true")
    options = parser.parse_args()
    if options.rss_limit_mib is not None and options.rss_limit_mib <= 0:
        parser.error("--rss-limit-mib must be positive")
    if options.elixir_points and not options.illumination_nif:
        parser.error("--elixir-points requires --illumination-nif")
    if options.interval_shadow and not options.illumination_nif:
        parser.error("--interval-shadow requires --illumination-nif")
    if options.discovery_node and not options.coordinator_name:
        parser.error("--discovery-node requires --coordinator-name")
    if options.combine_workers and not options.illumination_nif:
        parser.error("--combine-workers requires --illumination-nif")
    if options.timeout_s < 1:
        parser.error("--timeout-s must be positive")
    if options.publication_only and not options.report_stream:
        parser.error("--publication-only requires --report-stream")

    directory = Path(__file__).resolve().parents[2] / "orbital_mission_reference"
    command = [
        "mix", "run", "--no-compile", "../orbital_bench/dev/benchmark_refined_fleet.exs",
        str(options.assets), "--design", options.design, "--sites", str(options.sites), "--duration-s", str(options.duration_s),
        "--discovery-workers", str(options.workers), "--sparse", "--shared-sun",
        "--beam-intervals", "--path-budget", "100000000",
        "--pair-budget", "100000", "--path-cache-entries", "65536",
    ]
    if options.tracking_arrays:
        command.append("--tracking-arrays")
    if options.keep_out_detours:
        command.append("--keep-out-detours")
    if options.array_shading:
        command.append("--array-shading")
    if options.array_channel:
        command.extend(["--array-channel", options.array_channel])
    if options.circuit:
        command.extend(["--circuit", "--circuit-parallel", str(options.circuit_parallel)])
    if options.thermal:
        command.extend(["--thermal", options.thermal])
    if options.wheels:
        command.extend(["--wheels", options.wheels])
    if options.availability is not None:
        command.extend(["--availability", options.availability])
    if options.best_effort:
        command.append("--best-effort")
    if options.no_battery_checkpoints:
        command.append("--no-battery-checkpoints")
    if options.no_route_screens:
        command.append("--no-route-screens")
    if options.no_standby_bounds:
        command.append("--no-standby-bounds")
    if options.park_dwell is not None:
        command.extend(["--park-dwell", str(options.park_dwell)])
    if options.no_idle_horizon_bounds:
        command.append("--no-idle-horizon-bounds")
    if not options.no_idle_battery_bounds:
        command.append("--idle-battery-bounds")
    if options.reduced_demand:
        command.append("--reduced-demand")
    if options.verification_budget is not None:
        command.extend(["--verification-budget", str(options.verification_budget)])
    if options.partitioned_report:
        command.append("--partitioned-report")
    for name in ("prepare_nif", "platform_nif"):
        value = getattr(options, name)
        if value:
            command.extend(["--" + name.replace("_", "-"), str(value.resolve())])
    if options.plain_report and not options.report_stream:
        parser.error("--plain-report requires --report-stream")
    if options.assembled_output and options.report_stream:
        parser.error("choose assembled or incremental publication")
    if options.assembled_output:
        command.extend(["--assembled-output", str(options.assembled_output.resolve())])
    if options.plain_report:
        command.append("--plain-report")
    if options.publication_only:
        command.append("--publication-only")
    if options.report_stream:
        command.extend(["--report-stream", str(options.report_stream.resolve())])
    if options.coordinator_name:
        command = ["elixir", "--name", options.coordinator_name, "-S", *command]
    for node in options.discovery_node:
        command.extend(["--discovery-node", node])
    command.extend(["--requests-per-site", str(options.requests_per_site)])
    if options.admission:
        if options.spacecraft_grid_budget is not None:
            parser.error("choose --admission or --spacecraft-grid-budget")
        command.extend(["--admission", str(options.admission.resolve())])
    elif options.spacecraft_grid_budget is None:
        command.extend(["--sparse-grid-budget", "100000000"])
    else:
        command.extend(["--spacecraft-grid-budget", str(options.spacecraft_grid_budget)])
    for key in ("profile", "profile_mix", "luminous_efficacy", "coverage_target",
                "coverage_interval", "shell_radius_km", "max_gap_s",
                "max_shortfall_s", "handover_overlap_s"):
        if getattr(options, key) is not None:
            command.extend(["--" + key.replace("_", "-"), str(getattr(options, key))])
    if options.coverage_screen:
        command.append("--coverage-screen")
    if options.site_target is not None:
        command.extend(["--site-target", str(options.site_target)])
    if options.demand_seconds is not None:
        command.extend(["--demand-seconds", str(options.demand_seconds)])
    if options.illumination_nif:
        command.extend(["--illumination-nif", str(options.illumination_nif.resolve())])
    for name in ("anchor_step_s", "coarse_scan_s"):
        value = getattr(options, name)
        if value is not None:
            command.extend(["--" + name.replace("_", "-"), str(value)])
    if options.certified_interiors:
        command.append("--certified-interiors")
    if options.interval_shadow:
        command.append("--interval-shadow")
    if options.profile_discovery:
        command.append("--profile-discovery")
    if options.combine_workers:
        command.append("--combine-workers")
    if options.elixir_points:
        command.append("--elixir-points")
    if options.time_blocks:
        command.append("--time-blocks")
    if options.journal:
        command.extend(["--journal", str(options.journal.resolve())])
    started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="timed-refined-fleet-") as scratch:
        progress = Path(scratch) / "phase"
        proc = subprocess.Popen(
            command, cwd=directory, env={**os.environ, "MIX_ENV": "prod", "TMPDIR": scratch,
                              "ORBITAL_FLEET_PROGRESS_FILE": str(progress)},
            stdout=subprocess.PIPE, text=True, start_new_session=True,
        )
        try:
            rss_samples = []
            phase_rss = {}
            stop = None
            while True:
                remaining = options.timeout_s - (time.monotonic() - started)
                if remaining <= 0:
                    stop = "timed_out"
                    break
                try:
                    output, _ = proc.communicate(timeout=min(remaining, 1) if options.rss_limit_mib else remaining)
                    break
                except subprocess.TimeoutExpired:
                    if options.rss_limit_mib:
                        sample = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)],
                                                capture_output=True, text=True).stdout.strip()
                        if sample:
                            rss = int(sample) / 1024
                            rss_samples.append([round(time.monotonic() - started, 1), round(rss, 1)])
                            phase = progress.read_text() if progress.exists() else "vm_startup"
                            stats = phase_rss.setdefault(phase, {"first_mib": round(rss, 1), "peak_mib": 0})
                            stats["peak_mib"] = max(stats["peak_mib"], round(rss, 1))
                            if rss > options.rss_limit_mib:
                                stop = "rss_limit_exceeded"
                                break
            if stop:
                if proc.poll() is None:
                    os.killpg(proc.pid, signal.SIGKILL)
                proc.communicate()
                result = {"status": stop, "last_phase": progress.read_text() if progress.exists() else "vm_startup"}
                for key, pattern in [
                    ("trajectory_spool_bytes_at_stop", "orbital-anchors-*/*"),
                    ("opportunity_spool_bytes_at_stop", "orbital-opportunities-*/partitions"),
                ]:
                    result[key] = sum(f.stat().st_size for f in Path(scratch).glob(pattern) if f.is_file())
        except BaseException:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()
            raise
        else:
            if stop:
                pass
            elif proc.returncode:
                result = {"status": "failed", "exit_code": proc.returncode}
            else:
                result = json.loads(output)
        for suffix, key in ((".resources", "final_resource_assessments"),
                            (".workers", "final_resource_workers"),
                            (".certificates", "final_horizon_workers"),
                            (".horizon", "final_horizon_assessments")):
            assessments = progress.with_suffix(suffix)
            if assessments.is_file():
                result[key] = [json.loads(line) for line in assessments.read_text().splitlines()]
        schedule_progress = progress.with_suffix(".schedule")
        if schedule_progress.is_file():
            result["proposal_progress"] = json.loads(schedule_progress.read_text())
        proposals = progress.with_suffix(".proposals")
        if proposals.is_file():
            rows = [line.split() for line in proposals.read_text().splitlines(keepends=True)
                    if line.endswith("\n")]
            for key, durations in (
                ("proposal_timing_us", [int(t) for t, _ in rows]),
                ("physical_timing_us", [int(t) for t, reason in rows
                                        if reason != "insufficient_resource_budget"]),
                ("screened_timing_us", [int(t) for t, reason in rows if reason == "screened"]),
                ("post_screen_timing_us", [int(t) for t, reason in rows
                                           if reason not in {"insufficient_resource_budget", "screened"}]),
            ):
                if durations:
                    result[key] = {
                        "count": len(durations), "first": durations[0],
                        "median": statistics.median(durations),
                        "p90": sorted(durations)[(9 * len(durations) - 1) // 10],
                        "total": sum(durations),
                    }
        if options.rss_limit_mib:
            result.update(rss_limit_mib=options.rss_limit_mib, rss_samples_mib=rss_samples, phase_rss_mib=phase_rss)
            if result["status"] == "completed" and (options.assembled_output or options.report_stream):
                # Reconstruction and digest checks run only in the benchmark.
                production = [
                    stats["peak_mib"] for phase, stats in phase_rss.items()
                    if phase not in {"report_reconstruction", "benchmark_summary", "benchmark_hashes"}
                ]
                if production:
                    result["peak_rss_through_publication_mib"] = max(production)
        timeline = progress.with_suffix(".timeline")
        if timeline.is_file():
            phases = []
            for line in timeline.read_text().splitlines(keepends=True):
                if line.endswith("\n"):
                    stamp, phase = line.split()
                    phases.append((int(stamp), phase))
            if phases:
                result["phase_transitions"] = [
                    {"phase": phase, "since_preparation_s": (stamp - phases[0][0]) / 1000}
                    for stamp, phase in phases
                ]
                for suffix, key in [(".retained", "batch_retained_bytes"),
                                    (".prepared", "prepared_slot_occupancy")]:
                    series = progress.with_suffix(suffix)
                    if series.is_file():
                        result[key] = [
                            [(int(stamp) - phases[0][0]) / 1000, int(value)]
                            for line in series.read_text().splitlines(keepends=True)
                            if line.endswith("\n") for stamp, value in [line.split()]
                        ]
        result.update(
            assets=options.assets, sites=options.sites, duration_s=options.duration_s,
            peak_child_rss_mib=round(resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss /
                                     (1048576 if sys.platform == "darwin" else 1024), 1),
            wall_s=round(time.monotonic() - started, 3), deadline_s=options.timeout_s,
        )
    if options.rss_limit_mib and result["status"] == "completed" and result["peak_child_rss_mib"] > options.rss_limit_mib:
        result["status"] = "rss_limit_exceeded"
    result["route_screens"] = not options.no_route_screens
    result["battery_checkpoints"] = not (options.no_battery_checkpoints or options.no_route_screens)
    result["verification_budget"] = options.verification_budget
    result["design"] = options.design
    result["availability"] = (options.availability or "twilight") if options.duration_s == 86400 else "fixture"
    if options.coverage_target is not None:
        result["availability"] = options.coverage_interval or "alternating"
    has_profile = options.profile is not None or options.profile_mix is not None
    if has_profile:
        result["availability"] = "service_profiles"
    shared = options.demand_seconds is not None or options.coverage_target is not None or has_profile
    if options.publication_only and result["status"] == "completed" and shared:
        # The fixture numbers requests consecutively within each site's demand group.
        sites = {f"request-{i + 1}": i // options.requests_per_site
                 for i in range(options.sites * options.requests_per_site)}
        result.update(published_service(options.report_stream, sites, options.demand_seconds,
                                        max(600, options.timeout_s)))
    result["point_backend"] = "native" if options.illumination_nif and not options.elixir_points else "elixir"
    result["host"] = revisions(directory.parents[1])
    if options.illumination_nif:
        library = Path(str(options.illumination_nif) + ".so")
        if library.is_file():
            result["illumination_nif_sha256"] = hashlib.sha256(library.read_bytes()).hexdigest()
    print(json.dumps(result))
    return 0 if result["status"] == "completed" else 124 if result["status"] == "timed_out" else 1


if __name__ == "__main__":
    raise SystemExit(main())
