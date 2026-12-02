{
  config,
  lib,
  pkgs,
  ...
}:

let
  rtkExcludeGtScript = pkgs.writeText "rtk-exclude-gt.py" ''
    import json
    import os
    import re
    import stat
    import subprocess
    import sys
    import tempfile
    import tomllib

    TARGET = "gt"
    SECTION_RE = re.compile(r"^[ \t]*\[([^\[\]]+)\][ \t]*(?:#.*)?$")
    KEY_RE = re.compile(
        r"(?m)^[ \t]*(?:\"exclude_commands\"|'exclude_commands'|exclude_commands)[ \t]*="
    )

    def die(message):
        sys.stderr.write("rtk-exclude-gt: " + message + "\n")
        raise SystemExit(1)

    def config_base():
        xdg = os.environ.get("XDG_CONFIG_HOME", "")
        if xdg and os.path.isabs(xdg):
            return xdg
        home = os.environ.get("HOME", "")
        if not home:
            die("HOME is not set")
        return os.path.join(home, ".config")

    def ensure_config(rtk, path):
        if os.path.exists(path):
            return
        result = subprocess.run([rtk, "config", "--create"], capture_output=True, text=True)
        if result.returncode != 0:
            die("rtk config --create failed: " + (result.stderr or result.stdout).strip())
        if not os.path.exists(path):
            die("rtk config --create did not create " + path)

    def skip_string(text, index, path):
        index += 1
        while index < len(text):
            char = text[index]
            if char == "\\":
                index += 2
                continue
            if char == '"':
                return index + 1
            index += 1
        die("unterminated string in " + path)

    def skip_literal(text, index, path):
        index += 1
        while index < len(text):
            if text[index] == "'":
                return index + 1
            index += 1
        die("unterminated literal string in " + path)

    def array_span(text, index, path):
        start = index
        depth = 0
        while index < len(text):
            char = text[index]
            if char == '"':
                index = skip_string(text, index, path)
                continue
            if char == "'":
                index = skip_literal(text, index, path)
                continue
            if char == "#":
                newline = text.find("\n", index)
                if newline == -1:
                    die("unterminated array in " + path)
                index = newline
                continue
            if char == "[":
                depth += 1
            elif char == "]":
                depth -= 1
                if depth == 0:
                    return start, index + 1
            index += 1
        die("unterminated array in " + path)

    def find_hooks(text):
        offset = 0
        header_end = None
        section_end = len(text)
        for line in text.splitlines(keepends=True):
            match = SECTION_RE.match(line.rstrip("\n"))
            if match:
                name = match.group(1).strip()
                if header_end is None:
                    if name == "hooks":
                        header_end = offset + len(line)
                else:
                    section_end = offset
                    break
            offset += len(line)
        return header_end, section_end

    def render_inline(entries):
        return "[" + ", ".join(json.dumps(entry) for entry in entries) + "]"

    def render_multiline(entries):
        return "[\n" + "".join("    " + json.dumps(entry) + ",\n" for entry in entries) + "]"

    def splice(text, entries, path):
        header_end, section_end = find_hooks(text)
        if header_end is None:
            separator = "" if text == "" or text.endswith("\n") else "\n"
            return text + separator + "\n[hooks]\nexclude_commands = " + render_inline(entries) + "\n"
        match = KEY_RE.search(text, header_end, section_end)
        if not match:
            prefix = text[:header_end]
            separator = "" if prefix == "" or prefix.endswith("\n") else "\n"
            return prefix + separator + "exclude_commands = " + render_inline(entries) + "\n" + text[header_end:]
        index = match.end()
        while index < section_end and text[index] in " \t\r\n":
            index += 1
        if index >= section_end or text[index] != "[":
            die("hooks.exclude_commands is not an array in " + path)
        start, end = array_span(text, index, path)
        rendered = render_multiline(entries) if "\n" in text[start:end] else render_inline(entries)
        return text[:start] + rendered + text[end:]

    def write_atomic(path, text):
        target = os.path.realpath(path)
        directory = os.path.dirname(target)
        mode = 0o644
        if os.path.isfile(target):
            mode = stat.S_IMODE(os.stat(target).st_mode)
        mode |= stat.S_IRUSR | stat.S_IWUSR
        handle, temporary = tempfile.mkstemp(dir=directory, prefix=".rtk-config-", suffix=".toml")
        try:
            with os.fdopen(handle, "w", encoding="utf-8") as stream:
                stream.write(text)
                stream.flush()
                os.fsync(stream.fileno())
            os.chmod(temporary, mode)
            os.replace(temporary, target)
        except BaseException:
            os.unlink(temporary)
            raise

    def main():
        rtk = sys.argv[1]
        path = os.path.join(config_base(), "rtk", "config.toml")
        ensure_config(rtk, path)
        with open(path, "r", encoding="utf-8") as handle:
            text = handle.read()
        try:
            document = tomllib.loads(text)
        except tomllib.TOMLDecodeError as error:
            die("existing " + path + " is not valid TOML: " + str(error))
        hooks = document.get("hooks", {})
        if not isinstance(hooks, dict):
            die("hooks is not a table in " + path)
        current = hooks.get("exclude_commands", [])
        if not isinstance(current, list) or not all(isinstance(item, str) for item in current):
            die("hooks.exclude_commands is not a list of strings in " + path)
        if TARGET in current:
            return
        entries = current + [TARGET]
        updated = splice(text, entries, path)
        try:
            reparsed = tomllib.loads(updated)
        except tomllib.TOMLDecodeError as error:
            die("refusing to write invalid TOML to " + path + ": " + str(error))
        if reparsed.get("hooks", {}).get("exclude_commands") != entries:
            die("refusing to write " + path + ": hooks.exclude_commands did not round-trip")
        write_atomic(path, updated)

    main()
  '';
in
{
  options.home.ai-tools = {
    enable = lib.mkEnableOption "Shared AI command-line tools";
    gentlePackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.gentle-ai;
      description = "Gentle AI package, optionally wrapped by a client integration.";
    };
  };

  config = lib.mkIf config.home.ai-tools.enable {
    home.packages = [
      config.home.ai-tools.gentlePackage
      pkgs.engram
      pkgs.rtk
      pkgs.poppler-utils
    ];
    home.sessionVariables.RTK_TELEMETRY_DISABLED = "1";

    home.activation.excludeGasTownFromRtk = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
      config.lib.dag.entryAfter [ "linkGeneration" ] ''
        ${pkgs.python3}/bin/python3 ${rtkExcludeGtScript} ${pkgs.rtk}/bin/rtk
      ''
    );
  };
}
