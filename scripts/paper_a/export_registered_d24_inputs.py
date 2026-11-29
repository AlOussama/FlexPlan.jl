"""Export registered D24 reference demand and existing-fleet input chronology."""

import argparse
import csv
import hashlib
import json
import math
import shutil
from pathlib import Path


def write_rows(path, rows):
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def export(case_path, expected, output):
    raw = case_path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError("Prepared case bytes differ")
    case = json.loads(raw)
    mark = case["paper_a_registered_d24"]
    if mark["calendar_day"] != "2013-02-23" or case["baseMVA"] != 100 or len(case["nw"]) != 24:
        raise ValueError("Registered 100 MVA chronology required")
    network = case["paper_a_network"]
    names = network["retained_physical_buses"]
    islands = dict((name, index) for index, members in enumerate(network["network_islands"], 1)
                   for name in members)
    static = {bus["name"]: bus for bus in case["nw"]["1"]["bus"].values()}
    buses = [
        dict(case_id=expected, bus_id=name, island_id=islands[name],
             region_id=network["bus_to_region"][name], ordered_index=index,
             base_kV=static[name]["base_kv"], latitude=None, longitude=None,
             coordinate_rights="NOT_EXPORTED")
        for index, name in enumerate(names, 1)
    ]
    hours = []
    for hour in range(1, 25):
        snapshot = case["nw"][str(hour)]
        temporal = case["paper_a_temporal"][hour - 1]
        if temporal["delta_t_h"] != 1 or temporal["snapshot_id"] != snapshot["snapshot_id"]:
            raise ValueError(f"Invalid snapshot {hour}")
        labels = {int(key): bus["name"] for key, bus in snapshot["bus"].items()}
        load = {name: [] for name in names}
        installed = {name: {"wind": [], "pv": []} for name in names}
        potential = {name: {"wind": [], "pv": []} for name in names}
        for device in snapshot["load"].values():
            if device["status"]:
                load[labels[device["load_bus"]]].append(device["pd"] * case["baseMVA"])
        for device in snapshot["gen"].values():
            carrier = device["carrier"]
            if carrier not in {"onwind", "offwind-ac", "offwind-dc", "solar"}:
                continue
            name = labels[device["gen_bus"]]
            kind = "pv" if carrier == "solar" else "wind"
            capacity = device["n0"] * device["p_block_max_MW"]
            installed[name][kind].append(capacity)
            potential[name][kind].append(capacity * device["a_res"])
        for name in names:
            wind, pv = (math.fsum(installed[name][kind]) for kind in ("wind", "pv"))
            wind_potential, pv_potential = (math.fsum(potential[name][kind]) for kind in ("wind", "pv"))
            hours.append(dict(case_id=expected, timestamp=temporal["snapshot_id"], bus_id=name,
                              load=math.fsum(load[name]), wind_availability=wind_potential / wind if wind else None,
                              pv_availability=pv_potential / pv if pv else None, reference_wind=wind,
                              reference_pv=pv, potential_wind=wind_potential, potential_pv=pv_potential, dt=1))
    parent = output.parent.resolve(strict=True)
    if parent.drive.casefold() != "e:" or shutil.disk_usage(parent).free < 1024**2:
        raise ValueError("Writable E: output with sufficient free space required")
    out = parent / output.name
    out.mkdir()
    write_rows(out / "input_hour.csv", hours)
    write_rows(out / "bus_map.csv", buses)
    receipt = dict(case_sha256=expected, source_role="PREPARED_D24_ORIGINAL_INPUT_ONLY",
                   coordinates="NOT_EXPORTED", buses=len(buses), rows=len(hours),
                   demand_MWh=math.fsum(row["load"] * row["dt"] for row in hours),
                   reference_availability="existing-fleet capacity weighted, null when capacity is zero",
                   sha256={name: hashlib.sha256((out / name).read_bytes()).hexdigest()
                           for name in ("bus_map.csv", "input_hour.csv")})
    (out / "receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    return receipt


if __name__ == "__main__":
    arguments = argparse.ArgumentParser()
    arguments.add_argument("case", type=Path)
    arguments.add_argument("case_sha256")
    arguments.add_argument("output", type=Path)
    args = arguments.parse_args()
    print(json.dumps(export(args.case, args.case_sha256, args.output)))
