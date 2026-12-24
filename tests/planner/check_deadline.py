"""Offline deadline check for published_schedule_stress.dart --audit.

Optional dependency: ortools. Only tests whether every plated dish can be
ready by the target. Freshness is a separate objective. No model or network
access during verification.
"""
import argparse
import json
from pathlib import Path

from ortools.sat.python import cp_model


def check(case, seconds):
    model = cp_model.CpModel()
    jobs = case["jobs"]
    # All cleanup can run serially after dinner. Leave enough time for it.
    horizon = case["horizon"]
    limit = horizon + sum(max(job["durations"]) for job in jobs)
    capacities = case["capacity"]
    cooks = [[] for _ in range(capacities["cook"])]
    devices = {kind: [] for kind in capacities if kind != "cook"}
    starts, ends = {}, {}
    for job in jobs:
        key = job["id"]
        start = starts[key] = model.new_int_var(0, limit, "")
        end = ends[key] = model.new_int_var(0, horizon if job["serve"] else limit, "")
        times = job["durations"]
        duration = model.new_int_var(min(times), max(times), "")
        task = model.new_interval_var(start, duration, end, key)
        for kind in job["needs"]:
            if kind != "cook":
                devices[kind].append(task)
                continue
            if len(times) != len(cooks):
                raise ValueError(f"Missing cook durations for {key}")
            assigned = [model.new_bool_var("") for _ in cooks]
            model.add_exactly_one(assigned)
            for lane, minutes, present in zip(cooks, times, assigned):
                lane.append(model.new_optional_interval_var(start, minutes, end, present, ""))
    for job in jobs:
        for parent in job["parents"]:
            model.add(starts[job["id"]] >= ends[parent])
    for lane in cooks:
        model.add_no_overlap(lane)
    for kind, intervals in devices.items():
        if intervals:
            model.add_cumulative(intervals, [1] * len(intervals), capacities[kind])
    solver = cp_model.CpSolver()
    solver.parameters.max_time_in_seconds = seconds
    solver.parameters.num_workers = 4
    status = solver.solve(model)
    if status in (cp_model.OPTIMAL, cp_model.FEASIBLE):
        return "FEASIBLE"
    return solver.status_name(status)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--seconds", type=float, default=15)
    args = parser.parse_args()
    rows = args.log.read_text(encoding="utf-8-sig").splitlines()
    cases = [json.loads(row[6:]) for row in rows if row.startswith("audit ")]
    if not cases:
        raise SystemExit("No audit records. Run the stress tool with --audit.")
    for case in cases:
        print(case["profile"], f"#{case['round']}", check(case, args.seconds))


if __name__ == "__main__":
    main()
