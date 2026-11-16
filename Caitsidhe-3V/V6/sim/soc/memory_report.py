"""Inspect the trusted testbench's object-memory snapshots; no CPU memory access."""
import argparse
import csv
import json
from pathlib import Path


def load_snapshots(path):
    snapshots = {}
    with Path(path).open(newline="") as source:
        for row in csv.DictReader(source):
            index = int(row["snapshot"])
            metadata = {key: int(row[key]) for key in
                        ("cycles", "dma_reads", "dma_writes", "core_read_errors", "core_write_errors")}
            metadata["tag"] = int(row["tag"], 16)
            snapshot = snapshots.setdefault(index, {"metadata": metadata, "words": {}})
            if snapshot["metadata"] != metadata:
                raise ValueError(f"inconsistent snapshot metadata: {index}")
            address = int(row["address"], 16)
            if address in snapshot["words"]:
                raise ValueError(f"duplicate address {address:08x} in snapshot {index}")
            snapshot["words"][address] = {
                "value": int(row["value"], 16), "region": row["region"],
                "taint": row["taint"], "core_addressable": bool(int(row["core_addressable"])),
            }
    if not snapshots:
        raise ValueError("no snapshots found")
    expected_addresses = set(next(iter(snapshots.values()))["words"])
    for index, snapshot in snapshots.items():
        if set(snapshot["words"]) != expected_addresses:
            raise ValueError(f"incomplete snapshot: {index}")
    return snapshots


def write_report(path):
    path = Path(path)
    snapshots = load_snapshots(path)
    lines = ["CAITSIDHE - DUMP DO OBSERVADOR EXTERNO",
             "As regioes privadas foram lidas pelo testbench, nao pelo Core.",
             "Labels correspondem aos slots fixos da configuracao de demonstracao.", ""]
    previous = None
    for index, snapshot in sorted(snapshots.items()):
        meta, words = snapshot["metadata"], snapshot["words"]
        lines.append(f"Snapshot {index} tag=0x{meta['tag']:08x} ciclos={meta['cycles']} "
                     f"DMA R/W={meta['dma_reads']}/{meta['dma_writes']} "
                     f"erros Core R/W={meta['core_read_errors']}/{meta['core_write_errors']}")
        if previous is not None:
            changes = [(address, previous["words"][address]["value"], word)
                       for address, word in sorted(words.items())
                       if word["value"] != previous["words"][address]["value"]]
            if not changes:
                lines.append("  Nenhuma palavra alterada.")
            for address, old, word in changes:
                lines.append(f"  {address:08x} {word['region']:20s} {word['taint']:8s} "
                             f"{old:08x} -> {word['value']:08x}")
        else:
            lines.append("  Estado inicial provisionado antes da execucao do Core.")
        lines.append("")
        previous = snapshot
    report = path.with_name("memory_diff.txt")
    report.write_text("\n".join(lines))
    # A machine-readable companion can be used in a separate presentation viewer.
    path.with_name("memory.json").write_text(json.dumps(snapshots, indent=2))
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    args = parser.parse_args()
    print(write_report(args.csv).read_text())
