#!/usr/bin/env python3
"""Compile the negative derive fixtures and verify their diagnostics.

Each fixture is a complete Seal library source. It declares two metadata
comments:

  // expected-code: E2319   (or `macro` when the derive macro authored it)
  // expected-error: <substring>

The harness copies the package source into a temporary consumer package with
the dependency alias `serialization`, checks each fixture in release mode, and
requires the expected code, message, and a source span in the fixture file.
It prints each diagnostic and exits non-zero if any fixture does not match.
"""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests" / "derive_fail"
SEAL = Path(shutil.which("seal") or "seal")

CODE_PATTERN = re.compile(r"^//\s*expected-code:\s*(\S+)\s*$", re.MULTILINE)
ERROR_PATTERN = re.compile(r"^//\s*expected-error:\s*(.+?)\s*$", re.MULTILINE)
SPAN_PATTERN = re.compile(r"--> .*src/lib\.sl:\d+:\d+")

MANIFEST = """\
[project]
name = "derive-diagnostics"
language = "0.1"

[package]
name = "derive-diagnostics"
version = "0.1.0"
edition = "2026"
stdlib = "std"
macros = true

[dependencies]
serialization = { path = "lib" }
"""


def metadata(text: str, pattern: re.Pattern[str], field: str, fixture: Path) -> str:
    matches = pattern.findall(text)
    if len(matches) != 1:
        raise RuntimeError(
            f"{fixture.name}: expected exactly one `// {field}:` comment, found {len(matches)}"
        )
    return matches[0]


def check_fixture(project: Path, fixture: Path) -> list[str]:
    text = fixture.read_text(encoding="utf-8")
    expected_code = metadata(text, CODE_PATTERN, "expected-code", fixture)
    expected_error = metadata(text, ERROR_PATTERN, "expected-error", fixture)

    source = project / "src" / "lib.sl"
    source.write_text(text, encoding="utf-8")

    result = subprocess.run(
        [
            str(SEAL),
            "check",
            "--release",
            "--offline",
            "--color=never",
        ],
        cwd=project,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    output = result.stderr + result.stdout
    failures: list[str] = []

    if result.returncode != 1:
        failures.append(f"expected exit 1, got {result.returncode}")
    if expected_code == "macro":
        if not re.search(r"^error:", output, re.MULTILINE):
            failures.append("missing macro `error:` diagnostic")
        if re.search(r"^error\[E\d+\]", output, re.MULTILINE):
            failures.append("macro diagnostic unexpectedly carries a compiler code")
    elif f"error[{expected_code}]" not in output:
        failures.append(f"missing compiler code error[{expected_code}]")
    if expected_error not in output:
        failures.append(f"missing message fragment {expected_error!r}")
    if not SPAN_PATTERN.search(output):
        failures.append("diagnostic lost its source span in src/lib.sl")

    if failures:
        detail = "\n".join(f"  - {item}" for item in failures)
        raise RuntimeError(f"{fixture.name}:\n{detail}\n--- compiler output ---\n{output}")
    return [output.rstrip()]


def main() -> int:
    fixtures = sorted(FIXTURES.glob("*.sl"))
    if not fixtures:
        print(f"no fixtures found in {FIXTURES}", file=sys.stderr)
        return 1
    if not SEAL.is_file():
        print(f"seal binary not found: {SEAL}", file=sys.stderr)
        return 1

    temp_parent = ROOT / ".local" / "tmp"
    temp_parent.mkdir(parents=True, exist_ok=True)
    project = Path(tempfile.mkdtemp(prefix="derive-diagnostics-", dir=temp_parent))
    try:
        (project / "src").mkdir()
        (project / "lib").mkdir()
        shutil.copytree(ROOT / "src", project / "lib" / "src")
        shutil.copy2(ROOT / "seal.toml", project / "lib" / "seal.toml")
        (project / "seal.toml").write_text(MANIFEST, encoding="utf-8")

        failures = 0
        for fixture in fixtures:
            try:
                outputs = check_fixture(project, fixture)
            except RuntimeError as error:
                failures += 1
                print(f"FAIL {fixture.name}")
                print(error)
                continue
            print(f"PASS {fixture.name}")
            for output in outputs:
                for line in output.splitlines():
                    print(f"  {line}")
        if failures:
            print(f"{failures} fixture(s) failed", file=sys.stderr)
            return 1
        print(f"{len(fixtures)} fixture(s) passed")
        return 0
    finally:
        shutil.rmtree(project, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
