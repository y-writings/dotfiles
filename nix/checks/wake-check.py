"""Run both versions on one macOS runner. Print only aggregate measurements."""

import os
import pathlib
import re
import subprocess
import tempfile


def measure(version, directory):
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, HOME=home, SAMPLER=version, SENTINEL="private-env-marker")
        # EOF on the test stream intentionally asks launchd to restart the job.
        result = subprocess.run(
            ["/usr/bin/time", "-p", "/bin/zsh", "-f", f"{directory}/wake-check.zsh", "./finite-stream"],
            env=env, stderr=subprocess.PIPE, text=True,
        )
        assert result.returncode == 1
        logs = pathlib.Path(home, "Library/Logs/wake-check")
        samples = b"".join(log.read_bytes() for log in sorted(logs.glob("*.log")))
        assert samples.count(b"pressure=") == 6
        for marker in (b"private-argv-marker", b"private-env-marker", b"private-cwd-marker",
                       b"/Users/", b"/Applications/", os.getcwd().encode()):
            assert marker not in samples
        times = [s for s in result.stderr.splitlines() if s.startswith(("real ", "user ", "sys "))]
        assert len(times) == 3
        origins = [line for line in samples.splitlines(keepends=True) if line.startswith(b"origin ")]
        print(f"::notice::{version} 6 frames, {len(samples)} bytes, "
              f"origin={sum(map(len, origins))} bytes, {' '.join(times)}")
        return samples.decode()


def check(samples, children):
    assert re.search(r"^swap interval=[23]\.", samples, re.M)
    assert re.search(r" \d+=\d+/\d+/\d+/\d+", samples)
    frames = samples.split("\norigin ")[1:]
    assert len(frames) == 6
    for frame in frames:
        entries = dict(item.split("=") for item in frame.splitlines()[0].split())
        ids = []
        for child in children:
            parent, name, cwd = entries[str(child.pid)].split("/")
            assert parent == str(os.getpid()) and name == "cat"
            ids.append(cwd)
        assert ids[0].isdigit() and ids[0] == ids[1]
        assert ids[2].isdigit() and ids[0] != ids[2]
        assert ids[3].isdigit() and ids[4].isdigit() and ids[3] != ids[4]
        assert ids[5].isdigit() and ids[5] not in ids[:5]


# Nested roots, duplicate rows and PID reuse in the next sample.
example = """2027-01-01 12:00:00 JST start
origin 1=?/.herdr-wrapped/1 2=?/zed/1 3=2/nixd/1 4=3/eval/1 5=2/nixd/2 6=5/eval/2
app=Zed.app sum=999/0/0/0 1=5/0/0/0 2=10/0/0/0 3=20/0/0/0 4=30/0/0/0 4=30/0/0/0 5=40/0/0/0 6=?/?/?/?
2027-01-01 12:00:03 JST burst
origin 4=?/eval/1
app=eval sum=33/0/0/0 4=33/0/0/0
"""
totals = subprocess.check_output(
    ["awk", "-v", "roots=.herdr-wrapped,zed,nixd", "-f", "nix/home/files/wake-check/footprint.awk"],
    input=example, text=True,
)
assert sorted(line.split("start ")[1] for line in totals.splitlines()) == [
    ".herdr-wrapped[1] 5 B", "nixd[3] 50 B", "nixd[5] 40+ B", "zed[2] 10 B"
]


with tempfile.TemporaryDirectory(prefix="private-cwd-marker") as tmp:
    root = pathlib.Path(tmp)
    other = root / "other"
    removed = root / "removed"
    other.mkdir()
    removed.mkdir()
    missing = root / "missing"
    missing.mkdir()
    children = []
    try:
        for folder in (root, root, other, removed):
            children.append(subprocess.Popen(["/bin/cat"], cwd=folder, stdin=subprocess.PIPE))
        def probe():
            return subprocess.check_output(
                ["./probe", str(children[3].pid)], input=str(removed.resolve()), text=True,
            ).strip()

        before = probe()
        removed.rmdir()
        absent = probe()
        removed.mkdir()
        print(f"::notice::Original path lookup before={before}, removed={absent}, recreated={probe()}")
        for folder in (removed, missing):
            children.append(subprocess.Popen(["/bin/cat"], cwd=folder, stdin=subprocess.PIPE))
        missing.rmdir()
        measure("base-events", "base")
        check(measure("events", "nix/home/files/wake-check"), children)
    finally:
        for child in children:
            child.communicate()
