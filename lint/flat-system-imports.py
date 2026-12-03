import pathlib
import re
import sys


def strip_nix_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#[^\n]*", "", text)


def extract_top_level_imports_list(text: str) -> list[str]:
    clean = strip_nix_comments(text)
    lists: list[str] = []
    for match in re.finditer(r"(?<![A-Za-z0-9_.-])imports\s*=\s*\[", clean):
        start = match.end()
        depth = 1
        for idx in range(start, len(clean)):
            ch = clean[idx]
            if ch == "[":
                depth += 1
            elif ch == "]":
                depth -= 1
                if depth == 0:
                    lists.append(clean[start:idx])
                    break
    return lists


def extract_path_tokens(list_body: str) -> list[str]:
    return re.findall(r"(?:\.\.?/[^\s;\]\)]+)", list_body)


def check_system_dirs(root: pathlib.Path, errors: list[str]) -> None:
    for platform in ("linux", "darwin"):
        sys_dir = root / platform / "system"
        if not sys_dir.exists():
            continue
        for path in sorted(sys_dir.rglob("*.nix")):
            rel = path.relative_to(root).as_posix()
            if path.name == "default.nix":
                errors.append(
                    f"flat-system-imports: {rel} is forbidden; system modules must be imported directly without barrel default.nix files."
                )
                continue
            for body in extract_top_level_imports_list(path.read_text()):
                for token in extract_path_tokens(body):
                    if token.startswith("./"):
                        errors.append(
                            f"flat-system-imports: {rel} has nested relative import `{token}`; import sibling modules directly in hosts/<host>/default.nix."
                        )


def check_host_system_entries(root: pathlib.Path, errors: list[str]) -> None:
    hosts_dir = root / "hosts"
    if not hosts_dir.exists():
        return
    for entry in sorted(hosts_dir.glob("*/default.nix")):
        rel = entry.relative_to(root).as_posix()
        for body in extract_top_level_imports_list(entry.read_text()):
            for token in extract_path_tokens(body):
                if "/overlays/" in token or token.endswith("/overlays"):
                    errors.append(
                        f"flat-system-imports: {rel} imports overlay `{token}` as a module; wire overlays in flake builders."
                    )
                elif not token.endswith(".nix"):
                    errors.append(
                        f"flat-system-imports: {rel} uses implicit directory import `{token}`; import explicit .nix files."
                    )


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    errors: list[str] = []
    check_system_dirs(root, errors)
    check_host_system_entries(root, errors)
    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
