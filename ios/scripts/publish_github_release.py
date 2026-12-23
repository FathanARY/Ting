#!/usr/bin/env python3
"""Uploads Ting-iOS-SideStore.ipa to a GitHub Release and updates SHA256SUMS.txt.

Designed for Codemagic macOS builds (stdlib + curl only, zero external deps).

Environment variables:
  GITHUB_TOKEN        Required to publish. Fine-grained PAT with Contents: Read & write.
                      If unset/blank, exits 0 so Codemagic still keeps the build artifact.
  GITHUB_REPO         Target "owner/repo" (default: FathanARY/TingApp).
  GITHUB_RELEASE_TAG  Optional explicit tag override (e.g. v1.0.0).
  CM_TAG              Automatically populated by Codemagic on tag-triggered builds.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API_BASE = "https://api.github.com"
UPLOADS_BASE = "https://uploads.github.com"


def resolve_tag(pubspec_path: Path) -> str:
    explicit = os.environ.get("GITHUB_RELEASE_TAG", "").strip()
    if explicit:
        return explicit

    cm_tag = os.environ.get("CM_TAG", "").strip()
    if cm_tag:
        return cm_tag

    if pubspec_path.is_file():
        for line in pubspec_path.read_text(encoding="utf-8").splitlines():
            match = re.match(r"^\s*version\s*:\s*([0-9]+\.[0-9]+\.[0-9]+)", line)
            if match:
                return f"v{match.group(1)}"

    return "v1.0.0"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest().lower()


def merge_checksum_lines(existing_text: str, filename: str, digest: str) -> str:
    entries: dict[str, str] = {}
    for raw in existing_text.splitlines():
        line = raw.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) == 2:
            entries[parts[1].strip()] = parts[0].strip().lower()
    entries[filename] = digest.lower()
    return "\n".join(f"{entries[name]}  {name}" for name in sorted(entries)) + "\n"


def github_request(
    method: str,
    url: str,
    token: str,
    payload: dict | None = None,
    accept: str = "application/vnd.github+json",
) -> tuple[int, bytes]:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": accept,
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "TingApp-Codemagic-Publisher",
    }
    if data is not None:
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as err:
        return err.code, err.read()


def load_release_notes(repo_root: Path, tag: str) -> str | None:
    notes_path = repo_root / "RELEASE_NOTES.md"
    if not notes_path.is_file():
        return None
    raw = notes_path.read_text(encoding="utf-8").strip()
    if not raw:
        return None
    return raw.replace("{version}", tag)


def _needs_curated_body_update(existing_body: str, curated_notes: str) -> bool:
    trimmed = existing_body.strip()
    if not trimmed:
        return True
    first_heading = curated_notes.splitlines()[0].strip()
    if first_heading and first_heading in trimmed:
        return False
    # Upgrade auto-generated stub bodies (e.g. only "**Full Changelog**: ...") cleanly.
    lines = [ln.strip() for ln in trimmed.splitlines() if ln.strip()]
    return len(lines) <= 2 and all("Full Changelog" in ln or ln.startswith("## What's Changed") for ln in lines)


def get_or_create_release(
    repo: str,
    tag: str,
    token: str,
    release_notes: str | None = None,
) -> dict:
    status, body = github_request(
        "GET", f"{API_BASE}/repos/{repo}/releases/tags/{urllib.parse.quote(tag)}", token
    )
    if status == 200:
        release = json.loads(body.decode("utf-8"))
        if release_notes and _needs_curated_body_update(release.get("body") or "", release_notes):
            existing_body = (release.get("body") or "").strip()
            merged_body = (
                f"{release_notes}\n\n---\n\n{existing_body}"
                if existing_body
                else release_notes
            )
            patch_status, patch_body = github_request(
                "PATCH",
                f"{API_BASE}/repos/{repo}/releases/{release['id']}",
                token,
                payload={"body": merged_body},
            )
            if patch_status == 200:
                return json.loads(patch_body.decode("utf-8"))
        return release
    if status != 404:
        raise RuntimeError(f"Failed to query release {tag} (HTTP {status}): {body.decode('utf-8', 'replace')}")

    print(f"Release {tag} does not exist yet — creating release 'Ting! {tag}'...")
    payload: dict[str, object] = {
        "tag_name": tag,
        "name": f"Ting! {tag}",
        "draft": False,
        "prerelease": False,
        "generate_release_notes": True,
    }
    if release_notes:
        payload["body"] = release_notes
    status, body = github_request(
        "POST",
        f"{API_BASE}/repos/{repo}/releases",
        token,
        payload=payload,
    )
    if status in (200, 201):
        return json.loads(body.decode("utf-8"))
    if status == 422:
        # Parallel build created the release at the exact same moment — re-query cleanly.
        retry_status, retry_body = github_request(
            "GET", f"{API_BASE}/repos/{repo}/releases/tags/{urllib.parse.quote(tag)}", token
        )
        if retry_status == 200:
            return json.loads(retry_body.decode("utf-8"))
    raise RuntimeError(f"Failed to create release {tag} (HTTP {status}): {body.decode('utf-8', 'replace')}")


def delete_asset_if_present(repo: str, release: dict, asset_name: str, token: str) -> None:
    for asset in release.get("assets", []):
        if asset.get("name") == asset_name:
            asset_id = asset["id"]
            print(f"Replacing existing release asset '{asset_name}' (id={asset_id})...")
            status, body = github_request(
                "DELETE", f"{API_BASE}/repos/{repo}/releases/assets/{asset_id}", token
            )
            if status not in (200, 204, 404):
                raise RuntimeError(
                    f"Failed to delete existing asset '{asset_name}' (HTTP {status}): {body.decode('utf-8', 'replace')}"
                )


def upload_asset(repo: str, release_id: int, file_path: Path, asset_name: str, content_type: str, token: str) -> None:
    upload_url = (
        f"{UPLOADS_BASE}/repos/{repo}/releases/{release_id}/assets"
        f"?name={urllib.parse.quote(asset_name)}"
    )
    print(f"Uploading {asset_name} ({file_path.stat().st_size:,} bytes)...")
    with tempfile.NamedTemporaryFile("w+", encoding="utf-8", suffix=".json", delete=False) as resp_file:
        resp_path = Path(resp_file.name)

    try:
        cmd = [
            "curl",
            "--silent",
            "--show-error",
            "--retry",
            "3",
            "--retry-delay",
            "5",
            "-o",
            str(resp_path),
            "-w",
            "%{http_code}",
            "-X",
            "POST",
            "-H",
            f"Authorization: Bearer {token}",
            "-H",
            "Accept: application/vnd.github+json",
            "-H",
            "X-GitHub-Api-Version: 2022-11-28",
            "-H",
            f"Content-Type: {content_type}",
            "--data-binary",
            f"@{file_path}",
            upload_url,
        ]
        result = subprocess.run(cmd, capture_output=True, text=True)
        http_code = result.stdout.strip()
        if result.returncode != 0 or not http_code.startswith("2"):
            body_preview = resp_path.read_text(encoding="utf-8", errors="replace")[:500]
            raise RuntimeError(
                f"Upload failed for {asset_name} (exit={result.returncode}, HTTP={http_code}): "
                f"{result.stderr.strip()} {body_preview}".strip()
            )
    finally:
        resp_path.unlink(missing_ok=True)


def download_existing_checksums(repo: str, release: dict, token: str) -> str:
    for asset in release.get("assets", []):
        if asset.get("name") == "SHA256SUMS.txt":
            asset_id = asset["id"]
            asset_url = f"{API_BASE}/repos/{repo}/releases/assets/{asset_id}"
            # curl --location strips Authorization automatically on cross-host 302 redirects to GitHub blob storage.
            result = subprocess.run(
                [
                    "curl",
                    "--silent",
                    "--show-error",
                    "--fail",
                    "--location",
                    "-H",
                    f"Authorization: Bearer {token}",
                    "-H",
                    "Accept: application/octet-stream",
                    "-H",
                    "X-GitHub-Api-Version: 2022-11-28",
                    asset_url,
                ],
                capture_output=True,
                text=True,
            )
            if result.returncode == 0:
                return result.stdout
    return ""


def content_type_for_asset(asset_name: str) -> str:
    if asset_name.lower().endswith(".apk"):
        return "application/vnd.android.package-archive"
    if asset_name.lower().endswith(".txt"):
        return "text/plain"
    return "application/octet-stream"


def parse_cli_targets(argv: list[str], tag: str) -> list[tuple[Path, str]]:
    if len(argv) >= 3 and argv[1] == "--files":
        targets: list[tuple[Path, str]] = []
        for raw_path in argv[2:]:
            path = Path(raw_path).resolve()
            if not path.is_file():
                raise FileNotFoundError(f"asset file not found: {path}")
            targets.append((path, path.name))
        return targets

    asset_path = Path(argv[1]).resolve()
    if not asset_path.is_file():
        raise FileNotFoundError(f"asset file not found: {asset_path}")
    raw_asset_name = argv[2] if len(argv) >= 3 else "Ting-{version}-iOS-SideStore.ipa"
    return [(asset_path, raw_asset_name.replace("{version}", tag))]


def main(argv: list[str]) -> int:
    if len(argv) < 2 or (argv[1] == "--files" and len(argv) < 3):
        print(
            "Usage:\n"
            "  publish_github_release.py <path-to-asset> [asset-name]\n"
            "  publish_github_release.py --files <file1> [file2 ...]",
            file=sys.stderr,
        )
        return 2

    repo_root = Path(__file__).resolve().parents[2]
    tag = resolve_tag(repo_root / "pubspec.yaml")
    try:
        targets = parse_cli_targets(argv, tag)
    except FileNotFoundError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if not token:
        listed = ", ".join(str(p) for p, _ in targets)
        print(
            "GITHUB_TOKEN is not configured — skipping automatic GitHub Release upload.\n"
            "To enable auto-publish, add GITHUB_TOKEN to the 'github_release' environment group in Codemagic.\n"
            f"Artifacts remain downloadable from Codemagic Artifacts: {listed}"
        )
        return 0

    repo = os.environ.get("GITHUB_REPO", "FathanARY/TingApp").strip() or "FathanARY/TingApp"
    release_notes = load_release_notes(repo_root, tag)
    release = get_or_create_release(repo, tag, token, release_notes=release_notes)
    release_id = int(release["id"])

    uploaded_hashes: list[tuple[str, str]] = []
    for file_path, asset_name in targets:
        digest = sha256_file(file_path)
        print(f"Publishing '{asset_name}' to https://github.com/{repo}/releases/tag/{tag}")
        print(f"SHA-256: {digest}")
        delete_asset_if_present(repo, release, asset_name, token)
        upload_asset(repo, release_id, file_path, asset_name, content_type_for_asset(asset_name), token)
        uploaded_hashes.append((asset_name, digest))

    # Re-fetch release metadata right before updating SHA256SUMS.txt so concurrent builds merge cleanly.
    release = get_or_create_release(repo, tag, token)
    checksums = download_existing_checksums(repo, release, token)
    for asset_name, digest in uploaded_hashes:
        checksums = merge_checksum_lines(checksums, asset_name, digest)

    with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".txt", delete=False) as tmp:
        tmp.write(checksums)
        tmp_path = Path(tmp.name)

    try:
        delete_asset_if_present(repo, release, "SHA256SUMS.txt", token)
        upload_asset(repo, release_id, tmp_path, "SHA256SUMS.txt", "text/plain", token)
    finally:
        tmp_path.unlink(missing_ok=True)

    names = ", ".join(name for name, _ in uploaded_hashes)
    print(f"Published {names} & updated SHA256SUMS.txt on {release.get('html_url', tag)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
