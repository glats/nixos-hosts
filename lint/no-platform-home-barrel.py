import pathlib
import sys


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    forbidden = [
        root / "linux" / "home" / "default.nix",
        root / "darwin" / "home" / "default.nix",
    ]
    failed = False
    for path in forbidden:
        if path.exists():
            rel = path.relative_to(root)
            print(
                f"no-platform-home-barrel: {rel} is forbidden; "
                "put base settings in base.nix and list shared modules in shared-modules.nix.",
                file=sys.stderr,
            )
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
