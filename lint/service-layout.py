import pathlib
import re
import sys


def strip_nix_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#[^\n]*", "", text)


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    errors: list[str] = []

    darwin_top_services = root / "darwin" / "services"
    if darwin_top_services.exists():
        for path in sorted(darwin_top_services.rglob("*.nix")):
            rel = path.relative_to(root).as_posix()
            errors.append(
                f"service-layout: {rel} must live under darwin/system/services/<category>/<name>.nix."
            )

    for platform in ("linux", "darwin"):
        svc_dir = root / platform / "system" / "services"
        if not svc_dir.exists():
            continue
        for path in sorted(svc_dir.rglob("*.nix")):
            rel_svc = path.relative_to(svc_dir)
            if len(rel_svc.parts) < 2:
                rel = path.relative_to(root).as_posix()
                errors.append(
                    f"service-layout: {rel} must live inside a <category>/ subdirectory under {platform}/system/services/."
                )

    darwin_sys = root / "darwin" / "system"
    if darwin_sys.exists():
        for path in sorted(darwin_sys.rglob("*.nix")):
            rel = path.relative_to(root).as_posix()
            if rel.startswith("darwin/system/services/"):
                continue
            clean = strip_nix_comments(path.read_text())
            if re.search(r"\blaunchd\.(daemons|user\.agents)\b", clean):
                errors.append(
                    f"service-layout: {rel} declares a launchd service outside darwin/system/services/<category>/."
                )

    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
