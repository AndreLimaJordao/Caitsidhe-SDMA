"""Verify the actual snapshots of the reference live_demo.c (including edited seed/WORDS).

--check-step replays the already-built RTL with seven newline inputs to test Enter pauses.
This checker applies to live_demo.c's five-stage contract, not to arbitrary --source programs.
"""
import argparse
from pathlib import Path
import subprocess

from memory_report import load_snapshots

ROOT = Path(__file__).resolve().parents[2]


def check(path):
    snapshots = load_snapshots(path)
    assert list(snapshots) == list(range(7)), "expected seven snapshots"
    assert [s["metadata"]["tag"] for s in snapshots.values()] == [0, 1, 2, 3, 4, 5, 0xffffffff]
    assert all(len(s["words"]) == 7*64 for s in snapshots.values()), "incomplete object dump"
    count = snapshots[2]["metadata"]["dma_writes"]
    assert 1 <= count <= 64
    before, prepared, copied, transformed, rejected, blocked, final = snapshots.values()
    for i in range(64):
        a, p, c, q = 0x40000000+4*i, 0x40000100+4*i, 0x40010200+4*i, 0x40010000+4*i
        assert copied["words"][p]["value"] == (prepared["words"][a]["value"] if i < count else before["words"][p]["value"])
        assert transformed["words"][c]["value"] == (
            before["words"][q]["value"] ^ prepared["words"][a]["value"] if i < count else before["words"][c]["value"])
        for s in (prepared, copied, transformed, rejected, blocked, final):
            assert s["words"][q] == before["words"][q], "private source changed"
            assert s["words"][0x40010100+4*i] == before["words"][0x40010100+4*i], "isolated source changed"
    assert rejected["words"] == transformed["words"], "policy rejection changed memory"
    assert blocked["words"] == rejected["words"], "denied CPU access changed memory"
    assert final["words"] == blocked["words"]
    for index, reads, writes in ((1, 0, 0), (2, count, count), (3, 3*count, 2*count), (4, 3*count, 2*count), (5, 3*count, 2*count)):
        meta = snapshots[index]["metadata"]
        assert (meta["dma_reads"], meta["dma_writes"]) == (reads, writes)
    assert (blocked["metadata"]["core_read_errors"], blocked["metadata"]["core_write_errors"]) == (1, 1)
    print(f"PASS live demo: seven consistent snapshots; {count} words COPY/XOR; no memory changes on policy/firewall denials")
    return snapshots


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=ROOT / "sim/build/soc/custom")
    parser.add_argument("--check-step", type=Path, metavar="VVP", help="path to vvp executable")
    args = parser.parse_args()
    baseline = check(args.directory / "memory.csv")
    if args.check_step:
        replay = subprocess.run([str(args.check_step.resolve()), str((args.directory / "soc.vvp").resolve()),
                                 "+example=0", "+dump", "+step"], cwd=args.directory,
                                input="\n"*7, text=True, capture_output=True, timeout=30)
        (args.directory / "step.log").write_text(replay.stdout + replay.stderr)
        replay.check_returncode()
        assert replay.stdout.count("Pressione Enter") == 7
        assert "PASS SoC example" in replay.stdout
        assert check(args.directory / "memory.csv") == baseline, "step mode changed simulated state"
        print("PASS step mode: seven Enter prompts; identical memory and cycle counters")
