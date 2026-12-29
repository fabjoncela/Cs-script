"""Distinct durable installed-only native source closure; no runtime plan or writes to owner state.

The generated host and resulting holder still need independent hosted attestation,
fixed issuer admission, and genuine owner read-only acceptance. This generator
never downloads, compiles, executes, installs, publishes or admits anything.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

ROOT = "launcher/control-center/"
NATIVE = ROOT + "native/"
ADAPTER = NATIVE + "NativeDurableInstalledAdapter.ps1"
HOST = NATIVE + "NativeDurableInstalledCapture.cs"
MANIFEST = NATIVE + "durable-installed.review.json"
SOURCE_ROWS = (
    ADAPTER,
    ROOT + "CafeControlCenterInstall.psm1",
    ROOT + "CafeControlCenterIndependentProof.psm1",
    ROOT + "CafeCenterDurableStatusDiagnosticsReview.psm1",
    ROOT + "CafeControlCenterHomeStatusConsumerReview.ps1",
    ROOT + "CafeControlCenterHomeStatusTransportReview.ps1",
    "launcher/managed/CafeManagedInstallerAttestation.psm1",
    "launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1",
    "launcher/managed/CafeManagedGitHubReleaseLocator.psm1",
    "home-remote/managed/CafeManagedCore.psm1",
    "home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1",
    ROOT + "CafeCenterIndependentActiveSelectionReview.psm1",
    ROOT + "CafeCenterDurableInstalledStatusReview.psm1",
)
# Review of the unchanged fixed companion/controller lineage, not a runtime pin.
PROOFS = (
    ("proof/Home17/control-center-proof.jsonl", 11989, "f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa"),
    ("proof/Home19/control-center-proof.jsonl", 11828, "0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db"),
    ("proof/Independent20/control-center-proof.jsonl", 12402, "de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d"),
    ("proof/HomeController266/controller-proof.jsonl", 11683, "2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"),
    ("proof/SelectedStatusOnly/control-center-proof.jsonl", 11804, "11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024"),
)
CONTROLLER = {"version": "2026.12.26.6", "sourceSha": "555e0cb0227683f16892f19279eb5c94f964e2f0", "exeSha256": "93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894", "proofSha256": PROOFS[3][2]}
COMPANION = {"version": "2026.12.28.3", "sourceSha": "70cb16f564936c81d009321f788422ed452706c2", "tagObjectSha": "70cb16f564936c81d009321f788422ed452706c2", "runId": 52342283406, "artifactId": 18068249691, "archiveBytes": 35781, "archiveSha256": "3bb54b4c9f1fb4cfeb2ab3366f43889658cd359c41584c147b16ccffcfe0177d", "companionBytes": 113793, "companionSha256": "2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20", "proofBytes": 11804, "proofSha256": PROOFS[4][2]}


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def canonical(data: object) -> bytes:
    return json.dumps(data, ensure_ascii=True, separators=(",", ":")).encode("ascii")


def generate(repo: Path) -> dict[str, bytes]:
    rows = []
    for name in SOURCE_ROWS:
        data = (repo / name).read_bytes()
        if not 1 <= len(data) <= 2 * 1024 * 1024:
            raise ValueError("Expected bounded exact source closure")
        rows.append((name, len(data), digest(data)))
    rows.extend(PROOFS)
    if len(rows) != 18 or len({row[0] for row in rows}) != 18:
        raise ValueError("Unexpected durable resource inventory")
    closure = digest(("\n".join(sorted("|".join(map(str, row)) for row in rows)) + "\n").encode("ascii"))
    manifest = canonical({"schema": 1, "capability": "DurableInstalledActiveSelectionProofOnlyV1", "operationAuthority": "None", "controlsEnabled": False,
                          "repository": "fabjoncela/Cs-script", "controller": CONTROLLER, "selectedCompanion": COMPANION,
                          "verifierSha256": "0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab", "trustedRootSha256": "5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940",
                          "runtimeProofPolicy": "ExactAuthenticatedActiveSelectionAtCapture", "hostClosureSha256": closure})
    rows.append((MANIFEST, len(manifest), digest(manifest)))
    template = (repo / (NATIVE + "NativeDurableInstalledCapture.Template.cs")).read_text(encoding="utf-8")
    if template.count("/*DURABLE_EXACT_ROWS*/") != 1 or template.count("DURABLE_EXACT_CLOSURE") != 1:
        raise ValueError("Reviewed durable native host template changed")
    if any(not re.fullmatch(r"[a-zA-Z0-9._/-]+", r[0]) for r in rows):
        raise ValueError("Unsafe resource identity")
    body = "\n            ".join('new [] {"%s", "%s", "%s"},' % row for row in rows)
    host = template.replace("/*DURABLE_EXACT_ROWS*/", body).replace("DURABLE_EXACT_CLOSURE", closure).encode("utf-8")
    return {HOST: host, MANIFEST: manifest}


def write_sources(repo: Path, output: Path) -> None:
    repo, output = repo.resolve(), output.resolve()
    if output == repo or repo in output.parents or output.exists():
        raise ValueError("Fresh outside-repository scratch required")
    result = generate(repo)
    output.mkdir(exist_ok=False, parents=False)
    for name, data in result.items():
        path = output / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as stream:
            stream.write(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    write_sources(args.repo, args.output)
    print("Generated durable installed-status source only; no host compiled or admitted.")
