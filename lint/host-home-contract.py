import pathlib
import re
import sys


ALLOWED_HM_USER_ADAPTERS = {
    "linux/system/base/home-manager.nix",
    "darwin/system/home-manager.nix",
}


def strip_nix_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#[^\n]*", "", text)


def extract_brace_block(text: str, start_brace: int) -> str:
    depth = 0
    for idx in range(start_brace, len(text)):
        ch = text[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[start_brace : idx + 1]
    return text[start_brace:]


def extract_attr_rhs(entry: str, attr: str) -> str | None:
    match = re.search(rf"\b{re.escape(attr)}\s*=\s*", entry)
    if not match:
        return None
    brace_depth = 0
    bracket_depth = 0
    start = match.end()
    for idx in range(start, len(entry)):
        ch = entry[idx]
        if ch == "{":
            brace_depth += 1
        elif ch == "}":
            brace_depth -= 1
        elif ch == "[":
            bracket_depth += 1
        elif ch == "]":
            bracket_depth -= 1
        elif ch == ";" and brace_depth == 0 and bracket_depth == 0:
            return entry[start:idx]
    return None


def check_flake_home_configurations(root: pathlib.Path, errors: list[str]) -> None:
    flake_path = root / "flake.nix"
    if not flake_path.exists():
        return
    clean = strip_nix_comments(flake_path.read_text())
    match = re.search(r"\bhomeConfigurations\s*=", clean)
    if not match:
        return
    rest = clean[match.end() :]
    in_match = re.search(r"\bin\s*\{", rest)
    if in_match and (rest.find("{") == -1 or in_match.start() < rest.find("{") or rest.lstrip().startswith("let")):
        block_start = match.end() + in_match.end() - 1
    else:
        brace_idx = rest.find("{")
        if brace_idx == -1:
            return
        block_start = match.end() + brace_idx
    block = extract_brace_block(clean, block_start)

    for host_match in re.finditer(r"(\b[A-Za-z0-9_-]+)\s*=\s*baseHomeConfig\s*\{", block):
        host = host_match.group(1)
        entry_brace = host_match.end() - 1
        entry = extract_brace_block(block, entry_brace)
        expected = f"./hosts/{host}/home/default.nix"
        rhs = extract_attr_rhs(entry, "extraModules")
        if rhs is None:
            errors.append(
                f"host-home-contract: flake.nix homeConfigurations.{host} must set "
                f"extraModules = import {expected} {{ inherit inputs; }};"
            )
            continue
        expr = " ".join(rhs.split())
        expected_expr = f"import {expected} {{ inherit inputs; }}"
        if expr != expected_expr:
            errors.append(
                f"host-home-contract: flake.nix homeConfigurations.{host} extraModules "
                f"must be `{expected_expr}`, got `{expr}`."
            )


def check_host_home_entries(root: pathlib.Path, errors: list[str]) -> None:
    hosts_dir = root / "hosts"
    if not hosts_dir.exists():
        return
    for entry in sorted(hosts_dir.glob("*/home/default.nix")):
        clean = strip_nix_comments(entry.read_text()).lstrip()
        if not re.match(r"^\{\s*[^}]*\binputs\b[^}]*\}\s*:", clean, flags=re.DOTALL):
            rel = entry.relative_to(root)
            errors.append(
                f"host-home-contract: {rel} must be a function taking `{{ inputs }}:` "
                "and returning a Home Manager module list."
            )


def check_system_home_manager_leaks(root: pathlib.Path, errors: list[str]) -> None:
    scan_dirs = [
        root / "hosts",
        root / "linux" / "system",
        root / "darwin" / "system",
    ]
    for base in scan_dirs:
        if not base.exists():
            continue
        for path in sorted(base.rglob("*.nix")):
            rel = path.relative_to(root).as_posix()
            if rel in ALLOWED_HM_USER_ADAPTERS:
                continue
            if "/home/" in rel:
                continue
            clean = strip_nix_comments(path.read_text())
            if re.search(r"\bhome-manager\s*=\s*\{|\bhome-manager\.users\b", clean):
                errors.append(
                    f"host-home-contract: {rel} configures `home-manager` outside the "
                    "platform adapter; put host Home Manager settings in hosts/<host>/home/."
                )


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    errors: list[str] = []
    check_flake_home_configurations(root, errors)
    check_host_home_entries(root, errors)
    check_system_home_manager_leaks(root, errors)
    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
