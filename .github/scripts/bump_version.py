#!/usr/bin/env python3
"""Computes and applies the next semantic version + build number in pubspec.yaml.

Uses only Python stdlib so it runs cleanly on GitHub Actions, Codemagic, and local
machines without external dependencies.

Version bump rules when --bump=auto:
  - BREAKING CHANGE footer or "<type>(scope)!:" / "<type>!:" subject -> major
  - "feat:" / "feat(scope):" subject                                -> minor
  - Any other commit since the latest reachable vX.Y.Z tag          -> patch
  - Build number (+N) always increments monotonically by 1.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

PUBSPEC_VERSION_RE = re.compile(
    r"^(?P<prefix>\s*version\s*:\s*)"
    r"(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)"
    r"(?:\+(?P<build>\d+))?"
    r"(?P<suffix>\s*(?:#.*)?)$"
)
SEMVER_TAG_RE = re.compile(r"^v(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)$")
BREAKING_SUBJECT_RE = re.compile(r"^[a-z]+(?:\([^)]+\))?!:")
BREAKING_FOOTER_RE = re.compile(r"^BREAKING[ -]CHANGE\s*:", re.MULTILINE)
FEAT_SUBJECT_RE = re.compile(r"^feat(?:\([^)]+\))?:")


@dataclass(frozen=True)
class SemVer:
    major: int
    minor: int
    patch: int

    def as_tuple(self) -> tuple[int, int, int]:
        return (self.major, self.minor, self.patch)

    def bump(self, kind: str) -> "SemVer":
        if kind == "major":
            return SemVer(self.major + 1, 0, 0)
        if kind == "minor":
            return SemVer(self.major, self.minor + 1, 0)
        if kind == "patch":
            return SemVer(self.major, self.minor, self.patch + 1)
        raise ValueError(f"Unsupported bump kind: {kind}")

    def __str__(self) -> str:
        return f"{self.major}.{self.minor}.{self.patch}"


@dataclass(frozen=True)
class CommitRecord:
    subject: str
    body: str


@dataclass(frozen=True)
class BumpPlan:
    previous_version: SemVer
    previous_build: int
    previous_tag: str
    bump_kind: str
    new_version: SemVer
    new_build: int
    new_tag: str
    commits: list[CommitRecord]


def run_git(args: list[str], cwd: Path, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=check,
    )


def read_pubspec_version(pubspec_path: Path) -> tuple[SemVer, int]:
    text = pubspec_path.read_text(encoding="utf-8")
    for line in text.splitlines():
        match = PUBSPEC_VERSION_RE.match(line)
        if match:
            ver = SemVer(
                int(match.group("major")),
                int(match.group("minor")),
                int(match.group("patch")),
            )
            build = int(match.group("build")) if match.group("build") is not None else 0
            return ver, build
    raise ValueError(f"Could not find 'version: X.Y.Z+N' line in {pubspec_path}")


def write_pubspec_version(pubspec_path: Path, version: SemVer, build: int) -> None:
    raw = pubspec_path.read_bytes()
    newline = b"\r\n" if b"\r\n" in raw else b"\n"
    text = raw.decode("utf-8")
    lines = text.splitlines()
    replaced = False
    new_lines: list[str] = []
    for line in lines:
        match = PUBSPEC_VERSION_RE.match(line)
        if match and not replaced:
            new_lines.append(f"{match.group('prefix')}{version}+{build}{match.group('suffix')}")
            replaced = True
        else:
            new_lines.append(line)
    if not replaced:
        raise ValueError(f"Could not find 'version:' line in {pubspec_path}")
    trailing = newline if text.endswith(("\n", "\r\n")) else b""
    pubspec_path.write_bytes(newline.join(line.encode("utf-8") for line in new_lines) + trailing)


def list_all_semver_tags(repo_root: Path) -> dict[str, SemVer]:
    proc = run_git(["tag", "--list", "v*"], cwd=repo_root)
    tags: dict[str, SemVer] = {}
    for raw in proc.stdout.splitlines():
        tag = raw.strip()
        match = SEMVER_TAG_RE.match(tag)
        if match:
            tags[tag] = SemVer(
                int(match.group("major")),
                int(match.group("minor")),
                int(match.group("patch")),
            )
    return tags


def find_latest_reachable_tag(repo_root: Path) -> str:
    proc = run_git(
        ["describe", "--tags", "--abbrev=0", "--match", "v[0-9]*.[0-9]*.[0-9]*"],
        cwd=repo_root,
        check=False,
    )
    if proc.returncode != 0:
        return ""
    candidate = proc.stdout.strip()
    return candidate if SEMVER_TAG_RE.match(candidate) else ""


def read_commits_since(repo_root: Path, since_tag: str) -> list[CommitRecord]:
    rev_range = f"{since_tag}..HEAD" if since_tag else "HEAD"
    proc = run_git(
        ["log", "--no-merges", "--format=%s%x1f%b%x1e", rev_range],
        cwd=repo_root,
    )
    records: list[CommitRecord] = []
    for chunk in proc.stdout.split("\x1e"):
        chunk = chunk.strip()
        if not chunk:
            continue
        if "\x1f" in chunk:
            subject, body = chunk.split("\x1f", 1)
        else:
            subject, body = chunk, ""
        subject = subject.strip()
        if subject:
            records.append(CommitRecord(subject=subject, body=body.strip()))
    return records


def detect_bump_kind(commits: list[CommitRecord]) -> str:
    kind = "patch"
    for commit in commits:
        if BREAKING_SUBJECT_RE.match(commit.subject) or BREAKING_FOOTER_RE.search(commit.body):
            return "major"
        if FEAT_SUBJECT_RE.match(commit.subject):
            kind = "minor"
    return kind


def compute_bump_plan(repo_root: Path, mode: str) -> BumpPlan:
    pubspec_path = repo_root / "pubspec.yaml"
    pubspec_ver, current_build = read_pubspec_version(pubspec_path)
    all_tags = list_all_semver_tags(repo_root)
    reachable_tag = find_latest_reachable_tag(repo_root)

    base_ver = pubspec_ver
    if all_tags:
        highest_tag_ver = max(all_tags.values(), key=lambda v: v.as_tuple())
        if highest_tag_ver.as_tuple() > base_ver.as_tuple():
            base_ver = highest_tag_ver

    commits = read_commits_since(repo_root, reachable_tag)

    if mode == "auto":
        if not commits and reachable_tag:
            raise RuntimeError(
                f"No new commits since {reachable_tag}. "
                "Push commits first or run with explicit bump mode (patch/minor/major)."
            )
        bump_kind = detect_bump_kind(commits)
    elif mode in ("patch", "minor", "major"):
        bump_kind = mode
    else:
        raise ValueError(f"Invalid bump mode: {mode}")

    new_ver = base_ver.bump(bump_kind)
    new_build = current_build + 1
    new_tag = f"v{new_ver}"

    if new_tag in all_tags:
        raise RuntimeError(f"Target tag '{new_tag}' already exists in repository.")

    return BumpPlan(
        previous_version=pubspec_ver,
        previous_build=current_build,
        previous_tag=reachable_tag,
        bump_kind=bump_kind,
        new_version=new_ver,
        new_build=new_build,
        new_tag=new_tag,
        commits=commits,
    )


def write_github_outputs(plan: BumpPlan, output_file: str) -> None:
    if not output_file:
        return
    with Path(output_file).open("a", encoding="utf-8") as fh:
        fh.write(f"previous_version={plan.previous_version}\n")
        fh.write(f"previous_build={plan.previous_build}\n")
        fh.write(f"previous_tag={plan.previous_tag}\n")
        fh.write(f"bump_kind={plan.bump_kind}\n")
        fh.write(f"new_version={plan.new_version}\n")
        fh.write(f"new_build={plan.new_build}\n")
        fh.write(f"new_tag={plan.new_tag}\n")
        fh.write(f"commit_count={len(plan.commits)}\n")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Auto-bump Flutter pubspec.yaml version from Conventional Commits.")
    parser.add_argument(
        "--bump",
        choices=("auto", "patch", "minor", "major"),
        default="auto",
        help="Version bump mode (default: auto).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Compute and print the next version without modifying pubspec.yaml.",
    )
    parser.add_argument(
        "--repo-root",
        default=str(Path(__file__).resolve().parents[2]),
        help="Path to repository root containing pubspec.yaml.",
    )
    parser.add_argument(
        "--github-output",
        default=os.environ.get("GITHUB_OUTPUT", ""),
        help="Optional GitHub Actions output file path.",
    )
    args = parser.parse_args(argv)

    repo_root = Path(args.repo_root).resolve()
    try:
        plan = compute_bump_plan(repo_root, args.bump)
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if not args.dry_run:
        write_pubspec_version(repo_root / "pubspec.yaml", plan.new_version, plan.new_build)

    write_github_outputs(plan, args.github_output)

    mode_label = "DRY RUN" if args.dry_run else "APPLIED"
    print(f"[{mode_label}] Version bump ({plan.bump_kind}):")
    print(f"  pubspec.yaml : {plan.previous_version}+{plan.previous_build} -> {plan.new_version}+{plan.new_build}")
    print(f"  git tag      : {plan.previous_tag or '(none)'} -> {plan.new_tag}")
    print(f"  commits      : {len(plan.commits)} since {plan.previous_tag or 'initial commit'}")
    for commit in plan.commits[:15]:
        print(f"    - {commit.subject}")
    if len(plan.commits) > 15:
        print(f"    ... and {len(plan.commits) - 15} more")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
