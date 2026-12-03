import pathlib
import re
import sys


KNOWN_HOSTS = ("rog", "thinkcentre", "t14", "samsung", "macm5")
USER_DEFINITION_ALLOWLIST = {
    "linux/system/base/users.nix",
}


def strip_nix_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"#[^\n]*", "", text)


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    errors: list[str] = []

    hosts_dir = root / "hosts"
    discovered_hosts = (
        tuple(p.name for p in sorted(hosts_dir.iterdir()) if p.is_dir())
        if hosts_dir.exists()
        else ()
    )
    host_pattern = "|".join(sorted(set(KNOWN_HOSTS) | set(discovered_hosts)))
    secret_re = re.compile(rf"secrets/host/({host_pattern})/")
    user_home_re = re.compile(r"(/home/glats|/Users/juan)\b")
    darwin_uuid_re = re.compile(rf"\buuid_({host_pattern})\b")
    host_suite_re = re.compile(rf"(?:^|-)({host_pattern})$")

    for layer in ("linux", "darwin", "shared"):
        base = root / layer
        if not base.exists():
            continue
        for path in sorted(base.rglob("*.nix")):
            rel = path.relative_to(root).as_posix()
            clean = strip_nix_comments(path.read_text())

            if "/home/suites/" in rel:
                for part in path.relative_to(base).parts:
                    stem = part[:-4] if part.endswith(".nix") else part
                    if host_suite_re.search(stem):
                        errors.append(
                            f"no-host-leak-in-platform: {rel} places a host-specific suite in platform layer; move it under hosts/<host>/home/."
                        )
                        break

            for match in secret_re.finditer(clean):
                errors.append(
                    f"no-host-leak-in-platform: {rel} hardcodes `{match.group(0)}`; interpolate the host name instead."
                )

            if rel not in USER_DEFINITION_ALLOWLIST:
                for match in user_home_re.finditer(clean):
                    errors.append(
                        f"no-host-leak-in-platform: {rel} hardcodes `{match.group(1)}`; use config.home.homeDirectory or config.users.users.<user>.home."
                    )

            if layer == "darwin":
                for match in darwin_uuid_re.finditer(clean):
                    errors.append(
                        f"no-host-leak-in-platform: {rel} hardcodes `{match.group(0)}`; interpolate `uuid_${{host}}` instead."
                    )

    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
