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


def get_or_create_release(repo: str, tag: str, token: str) -> dict:
    status, body = github_request(
        "GET", f"{API_BASE}/repos/{repo}/releases/tags/{urllib.parse.quote(tag)}", token
    )
    if status == 200:
        return json.loads(body.decode("utf-8"))
    if status != 404:
        raise RuntimeError(f"Failed to query release {tag} (HTTP {status}): {body.decode('utf-8', 'replace')}")

    print(f"Release {tag} does not exist yet — creating release 'Ting! {tag}'...")
    status, body = github_request(
        "POST",
        f"{API_BASE}/repos/{repo}/releases",
        token,
        payload={
            "tag_name": tag,
            "name": f"Ting! {tag}",
            "draft": False,
            "prerelease": False,
            "generate_release_notes": True,
        },
    )
    if status not in (200, 201):
        raise RuntimeError(f"Failed to create release {tag} (HTTP {status}): {body.decode('utf-8', 'replace')}")
    return json.loads(body.decode("utf-8"))


def delete_asset_if_present(repo: str, release: dict, asset_name: str, token: str) -> None:
    for asset in release.get("assets", []):
        if asset.get("name") == asset_name:
            asset_id = asset["id"]
            print(f"Replacing existing release asset '{asset_name}' (id={asset_id})...")
            status, body = github_request(
                "DELETE", f"{API_BASE}/repos/{repo}/releases/assets/{asset_id}", token
            )
            if status not in (200, 204):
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


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("Usage: publish_github_release.py <path-to-ipa> [asset-name]", file=sys.stderr)
        return 2

    ipa_path = Path(argv[1]).resolve()
    raw_asset_name = argv[2] if len(argv) >= 3 else "Ting-{version}-iOS-SideStore.ipa"

    if not ipa_path.is_file():
        print(f"error: asset file not found: {ipa_path}", file=sys.stderr)
        return 1

    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if not token:
        print(
            "GITHUB_TOKEN is not configured — skipping automatic GitHub Release upload.\n"
            "To enable auto-publish, add GITHUB_TOKEN to the 'github_release' environment group in Codemagic.\n"
            f"Artifact remains downloadable from Codemagic Artifacts: {ipa_path}"
        )
        return 0

    repo = os.environ.get("GITHUB_REPO", "FathanARY/TingApp").strip() or "FathanARY/TingApp"
    repo_root = Path(__file__).resolve().parents[2]
    tag = resolve_tag(repo_root / "pubspec.yaml")
    asset_name = raw_asset_name.replace("{version}", tag)
    ipa_sha256 = sha256_file(ipa_path)

    print(f"Publishing '{asset_name}' to https://github.com/{repo}/releases/tag/{tag}")
    print(f"SHA-256: {ipa_sha256}")

    release = get_or_create_release(repo, tag, token)
    release_id = int(release["id"])

    delete_asset_if_present(repo, release, asset_name, token)
    upload_asset(repo, release_id, ipa_path, asset_name, "application/octet-stream", token)

    existing_sums = download_existing_checksums(repo, release, token)
    updated_sums = merge_checksum_lines(existing_sums, asset_name, ipa_sha256)

    with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".txt", delete=False) as tmp:
        tmp.write(updated_sums)
        tmp_path = Path(tmp.name)

    try:
        delete_asset_if_present(repo, release, "SHA256SUMS.txt", token)
        upload_asset(repo, release_id, tmp_path, "SHA256SUMS.txt", "text/plain", token)
    finally:
        tmp_path.unlink(missing_ok=True)

    print(f"Published {asset_name} & updated SHA256SUMS.txt on {release.get('html_url', tag)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
