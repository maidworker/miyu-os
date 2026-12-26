#!/usr/bin/env python3
"""Count FOS C and Fabric implementation lines for the FabricRuntime build."""
from __future__ import annotations

import argparse
from pathlib import Path


def strip_c_comments(source: str) -> str:
    out: list[str] = []
    i = 0
    state = "code"
    quote = ""
    while i < len(source):
        ch = source[i]
        nxt = source[i + 1] if i + 1 < len(source) else ""
        if state == "line":
            if ch == "\n":
                out.append(ch)
                state = "code"
            else:
                out.append(" ")
            i += 1
            continue
        if state == "block":
            if ch == "*" and nxt == "/":
                out.extend("  ")
                i += 2
                state = "code"
            else:
                out.append("\n" if ch == "\n" else " ")
                i += 1
            continue
        if state == "string":
            out.append(ch)
            if ch == "\\" and nxt:
                out.append(nxt)
                i += 2
                continue
            if ch == quote:
                state = "code"
            i += 1
            continue
        if ch == "/" and nxt == "/":
            out.extend("  ")
            i += 2
            state = "line"
        elif ch == "/" and nxt == "*":
            out.extend("  ")
            i += 2
            state = "block"
        elif ch in ('"', "'"):
            quote = ch
            state = "string"
            out.append(ch)
            i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def select_fabric_runtime_branch(source: str, enabled: bool) -> str:
    output: list[str] = []
    stack: list[tuple[bool, bool, bool]] = []
    active = True
    for line in source.splitlines():
        directive = line.strip()
        if directive in ("#ifdef FOS_FABRIC_RUNTIME", "#ifndef FOS_FABRIC_RUNTIME"):
            condition = enabled if directive.startswith("#ifdef") else not enabled
            stack.append((active, condition, True))
            active = active and condition
        elif directive.startswith(("#if ", "#if\t", "#ifdef ", "#ifndef ")):
            stack.append((active, True, False))
        elif directive == "#else" and stack:
            parent, condition, is_target = stack[-1]
            if is_target:
                stack[-1] = (parent, condition, False)
                active = parent and not condition
        elif directive.startswith("#elif") and stack:
            parent, condition, is_target = stack[-1]
            if is_target:
                active = parent and not condition
        elif directive == "#endif" and stack:
            parent, _, _ = stack.pop()
            active = parent
        elif active:
            output.append(line)
    return "\n".join(output)


def count_lines(path: Path, language: str, fabric_runtime: bool = True) -> int:
    source = path.read_text(encoding="utf-8", errors="replace")
    if language == "C":
        source = select_fabric_runtime_branch(source, fabric_runtime)
        source = strip_c_comments(source)
    else:
        source = "\n".join(line for line in source.splitlines() if not line.lstrip().startswith("^"))
    return sum(bool(line.strip()) for line in source.splitlines())


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fos-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--fabric-root", type=Path, required=True)
    parser.add_argument("--profile", choices=("fabric-runtime", "legacy"), default="fabric-runtime")
    args = parser.parse_args()
    fabric_runtime = args.profile == "fabric-runtime"
    fos = args.fos_root.resolve()
    fabric = args.fabric_root.resolve()

    excluded = {"third_party", "tests", "assets", "build"}
    c_files = [
        path for path in fos.rglob("*.c")
        if not any(part in excluded for part in path.relative_to(fos).parts)
        and path.relative_to(fos).as_posix() != "boot/libc.c"
    ]
    fabric_dir = fabric / "packages" / "fos" / "src"
    fabric_files = [fos / "kernel.f"]
    fabric_files.extend(path for path in fabric_dir.glob("*.f") if path.name != "runtime.f")
    fabric_files = [path for path in fabric_files if path.is_file()]

    c_count = sum(count_lines(path, "C", fabric_runtime) for path in c_files)
    fabric_count = sum(count_lines(path, "Fabric") for path in fabric_files)
    total = c_count + fabric_count
    share = (100.0 * fabric_count / total) if total else 0.0
    needed = max(0, (3 * c_count - fabric_count + 3) // 4)

    print(f"FOS implementation source baseline ({args.profile} build profile)")
    print(f"C files: {len(c_files)} | implementation lines: {c_count}")
    print(f"Fabric files: {len(fabric_files)} | implementation lines: {fabric_count}")
    print(f"Fabric share: {share:.1f}% | C share: {100.0 - share:.1f}%")
    print(f"Approximate C lines that must move to Fabric to reach 75/25: {needed}")
    print("\nC source breakdown:")
    for path in sorted(c_files):
        print(f"  {path.relative_to(fos)}: {count_lines(path, 'C', fabric_runtime)}")
    print("\nFabric source breakdown:")
    for path in sorted(fabric_files):
        label = path.relative_to(fabric) if path.is_relative_to(fabric) else Path("kernel.f")
        print(f"  {label}: {count_lines(path, 'Fabric')}")


if __name__ == "__main__":
    main()
