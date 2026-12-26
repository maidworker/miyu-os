#!/usr/bin/env python3
"""Ed25519 signing and verification for FOS repository catalogs and package blobs.

Requires: python -m pip install cryptography
Signatures cover the exact bytes on disk; no newline or encoding normalization occurs.
"""
from __future__ import annotations
import argparse
import base64
import hashlib
import json
import os
import sys
from pathlib import Path

try:
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
except ImportError:
    print("repo_sign.py requires 'cryptography' (pip install cryptography)", file=sys.stderr)
    raise SystemExit(2)


def load_private(path: Path) -> Ed25519PrivateKey:
    key = serialization.load_pem_private_key(path.read_bytes(), password=None)
    if not isinstance(key, Ed25519PrivateKey):
        raise ValueError(f"{path} is not an Ed25519 private key")
    return key


def load_public(path: Path) -> Ed25519PublicKey:
    key = serialization.load_pem_public_key(path.read_bytes())
    if not isinstance(key, Ed25519PublicKey):
        raise ValueError(f"{path} is not an Ed25519 public key")
    return key


def write_signature(key: Ed25519PrivateKey, source: Path, output: Path, kind: str) -> None:
    raw = source.read_bytes()
    signature = key.sign(raw)
    envelope = {
        "format": "FOS-ED25519-1",
        "kind": kind,
        "sha256": hashlib.sha256(raw).hexdigest(),
        "size": len(raw),
        "signature": base64.b64encode(signature).decode("ascii"),
    }
    output.write_text(json.dumps(envelope, sort_keys=True, separators=(",", ":")) + "\n", encoding="ascii")


def verify(key: Ed25519PublicKey, source: Path, signature_path: Path, expected_kind: str) -> None:
    raw = source.read_bytes()
    envelope = json.loads(signature_path.read_text(encoding="ascii"))
    if envelope.get("format") != "FOS-ED25519-1" or envelope.get("kind") != expected_kind:
        raise ValueError("unsupported signature envelope or wrong artifact type")
    if envelope.get("size") != len(raw):
        raise ValueError("signed artifact size mismatch")
    if envelope.get("sha256") != hashlib.sha256(raw).hexdigest():
        raise ValueError("signed artifact digest mismatch")
    signature = base64.b64decode(envelope["signature"], validate=True)
    if len(signature) != 64:
        raise ValueError("invalid Ed25519 signature length")
    key.verify(signature, raw)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    kg = sub.add_parser("keygen", help="create an Ed25519 repository keypair")
    kg.add_argument("--private", type=Path, required=True)
    kg.add_argument("--public", type=Path, required=True)
    for name in ("sign-catalog", "sign-package"):
        p = sub.add_parser(name)
        p.add_argument("--key", type=Path, required=True)
        p.add_argument("--input", type=Path, required=True)
        p.add_argument("--signature", type=Path, required=True)
    for name in ("verify-catalog", "verify-package"):
        p = sub.add_parser(name)
        p.add_argument("--key", type=Path, required=True)
        p.add_argument("--input", type=Path, required=True)
        p.add_argument("--signature", type=Path, required=True)
    args = parser.parse_args()
    try:
        if args.command == "keygen":
            if args.private.exists() or args.public.exists():
                raise ValueError("refusing to overwrite an existing key; move it first")
            args.private.parent.mkdir(parents=True, exist_ok=True)
            args.public.parent.mkdir(parents=True, exist_ok=True)
            private = Ed25519PrivateKey.generate()
            args.private.write_bytes(private.private_bytes(
                serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                serialization.NoEncryption()))
            os.chmod(args.private, 0o600)
            args.public.write_bytes(private.public_key().public_bytes(
                serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo))
            print(f"created private key: {args.private}\ncreated public key:  {args.public}")
            return 0
        if args.command.startswith("sign-"):
            kind = "catalog" if args.command.endswith("catalog") else "package"
            write_signature(load_private(args.key), args.input, args.signature, kind)
            print(f"signed {args.input} -> {args.signature}")
            return 0
        kind = "catalog" if args.command.endswith("catalog") else "package"
        verify(load_public(args.key), args.input, args.signature, kind)
        print(f"TRUSTED: {args.input}")
        return 0
    except Exception as exc:
        print(f"UNTRUSTED: {exc}", file=sys.stderr)
        return 1

if __name__ == "__main__":
    raise SystemExit(main())
