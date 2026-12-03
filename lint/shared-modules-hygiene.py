import pathlib
import re
import sys


def strip_nix_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#[^\n]*", "", text)


def extract_list_tokens(text: str) -> list[str]:
    clean = strip_nix_comments(text)
    tokens: list[str] = []
    for match in re.finditer(r"(\.\.?/[^\s;\]\)]+|inputs\.[A-Za-z0-9_.-]+)", clean):
        tokens.append(match.group(1))
    return tokens


def check_platform_shared_modules(root: pathlib.Path, platform: str, errors: list[str]) -> None:
    home_dir = root / platform / "home"
    shared_file = home_dir / "shared-modules.nix"
    if not shared_file.exists():
        return

    clean = strip_nix_comments(shared_file.read_text())
    tokens = extract_list_tokens(clean)
    seen: set[str] = set()
    registered_local: set[str] = set()
    has_sops_input = "inputs.sops-nix.homeManagerModules.sops" in tokens

    for token in tokens:
        if token in seen:
            errors.append(
                f"shared-modules-hygiene: {platform}/home/shared-modules.nix lists `{token}` more than once."
            )
        seen.add(token)
        if token.startswith("./"):
            registered_local.add((home_dir / token[2:]).resolve().as_posix())

    sops_wrapper = home_dir / "sops.nix"
    if has_sops_input and sops_wrapper.exists():
        wrapper_clean = strip_nix_comments(sops_wrapper.read_text())
        if "inputs.sops-nix.homeManagerModules.sops" in wrapper_clean:
            errors.append(
                f"shared-modules-hygiene: {platform}/home/sops.nix duplicates inputs.sops-nix.homeManagerModules.sops already imported in shared-modules.nix; import ../../shared/sops.nix directly."
            )

    host_refs: set[str] = set()
    hosts_dir = root / "hosts"
    if hosts_dir.exists():
        for host_file in sorted(hosts_dir.glob("*/home/*.nix")):
            host_clean = strip_nix_comments(host_file.read_text())
            for match in re.finditer(r"(\.\.?/[^\s;\]\)]+)", host_clean):
                ref = match.group(1)
                resolved = (host_file.parent / ref).resolve()
                host_refs.add(resolved.as_posix())
                if resolved.is_dir():
                    host_refs.add((resolved / "default.nix").resolve().as_posix())

    for path in sorted(home_dir.glob("*.nix")):
        if path.name == "shared-modules.nix":
            continue
        resolved = path.resolve().as_posix()
        if resolved not in registered_local and resolved not in host_refs:
            rel = path.relative_to(root).as_posix()
            errors.append(
                f"shared-modules-hygiene: {rel} is not listed in {platform}/home/shared-modules.nix or imported by any hosts/<host>/home/ entry."
            )


def check_host_home_explicit_paths(root: pathlib.Path, errors: list[str]) -> None:
    hosts_dir = root / "hosts"
    if not hosts_dir.exists():
        return
    for entry in sorted(hosts_dir.glob("*/home/default.nix")):
        clean = strip_nix_comments(entry.read_text())
        for match in re.finditer(r"(\.\.?/[^\s;\]\)\"']+)", clean):
            token = match.group(1)
            if "/pkgs/" in token:
                continue
            if not token.endswith(".nix"):
                rel = entry.relative_to(root).as_posix()
                errors.append(
                    f"shared-modules-hygiene: {rel} uses implicit directory import `{token}`; import explicit .nix files."
                )


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    errors: list[str] = []
    for platform in ("linux", "darwin"):
        check_platform_shared_modules(root, platform, errors)
    check_host_home_explicit_paths(root, errors)
    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
