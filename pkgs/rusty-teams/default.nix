{
  lib,
  stdenvNoCC,
  fetchurl,
  _7zz,
  appimageTools,
}:

let
  version = "0.8.0";

  # macOS (Apple Silicon) - .zip containing .app bundle
  darwinSrc = fetchurl {
    url = "https://github.com/danieldaeschle/rusty-teams/releases/download/v${version}/rusty-teams-${version}-macos-arm64.zip";
    sha256 = "sha256-tvN0GbDb8XESjyqPhviiZwIytuKtvy1NB/Cq0k365O4=";
  };

  # Linux (x86_64) - AppImage
  linuxSrc = fetchurl {
    url = "https://github.com/danieldaeschle/rusty-teams/releases/download/v${version}/rusty-teams-${version}-linux-x86_64.AppImage";
    sha256 = "sha256-RAsiJmOIVK3WMTKmqSjYH4COq683MrAlbDKW/lZ2cB8=";
  };

  # macOS: extract zip and copy .app to $out/Applications
  darwinDerivation = stdenvNoCC.mkDerivation {
    pname = "rusty-teams";
    inherit version;
    src = darwinSrc;
    nativeBuildInputs = [ _7zz ];
    unpackPhase = ''
      runHook preUnpack
      7zz x -sns- "$src"
      runHook postUnpack
    '';
    dontBuild = true;
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -R "Rusty Teams.app" "$out/Applications/"
      runHook postInstall
    '';
    meta = {
      description = "A fast, native Microsoft Teams chat client in pure Rust";
      homepage = "https://github.com/danieldaeschle/rusty-teams";
      license = lib.licenses.mit;
      platforms = [ "aarch64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  # Linux: wrap AppImage with appimageTools and install desktop/metainfo
  linuxDerivation = appimageTools.wrapType2 {
    pname = "rusty-teams";
    inherit version;
    src = linuxSrc;
    extraInstallCommands = ''
            # Install desktop file
            mkdir -p $out/share/applications
            cat > $out/share/applications/rusty-teams.desktop <<'EOF'
      [Desktop Entry]
      Type=Application
      Name=Rusty Teams
      GenericName=Microsoft Teams client
      Comment=A fast, native Microsoft Teams chat client
      Exec=rusty-teams
      TryExec=rusty-teams
      Icon=rusty-teams
      StartupWMClass=rusty-teams
      Terminal=false
      Categories=Network;InstantMessaging;Chat;
      Keywords=Teams;Chat;Microsoft;
      X-AppImage-Integrate=false
      EOF
            # Install metainfo
            mkdir -p $out/share/metainfo
            cat > $out/share/metainfo/io.github.danieldaeschle.RustyTeams.metainfo.xml <<'EOF'
      <?xml version="1.0" encoding="UTF-8"?>
      <component type="desktop-application">
        <id>io.github.danieldaeschle.RustyTeams</id>
        <metadata_license>CC0-1.0</metadata_license>
        <project_license>MIT</project_license>
        <name>Rusty Teams</name>
        <summary>A fast, native Microsoft Teams chat client</summary>
        <developer id="io.github.danieldaeschle">
          <name>Daniel Däschle</name>
        </developer>
        <description>
          <p>
            Rusty Teams is a native Microsoft Teams client written in Rust. It signs in through
            a Teams web page in your own browser, never sees your password and keeps a local
            cache, so chats open instantly and stay readable offline.
          </p>
          <ul>
            <li>Chats, channels, meetings and calls with video and screen sharing</li>
            <li>Desktop notifications and a tray icon</li>
            <li>Needs a Chromium- or Firefox-based browser for the Teams session</li>
          </ul>
        </description>
        <launchable type="desktop-id">rusty-teams.desktop</launchable>
        <icon type="stock">rusty-teams</icon>
        <url type="homepage">https://github.com/danieldaeschle/rusty-teams</url>
        <url type="bugtracker">https://github.com/danieldaeschle/rusty-teams/issues</url>
        <categories>
          <category>Network</category>
          <category>InstantMessaging</category>
          <category>Chat</category>
        </categories>
        <keywords>
          <keyword>Teams</keyword>
          <keyword>Chat</keyword>
          <keyword>Microsoft</keyword>
        </keywords>
        <provides>
          <binary>rusty-teams</binary>
        </provides>
        <content_rating type="oars-1.1">
          <content_attribute id="social-chat">intense</content_attribute>
          <content_attribute id="social-audio">intense</content_attribute>
        </content_rating>
        <releases>
          <release version="${version}" date="2026-12-13"/>
        </releases>
      </component>
      EOF
    '';
    meta = {
      description = "A fast, native Microsoft Teams chat client in pure Rust";
      homepage = "https://github.com/danieldaeschle/rusty-teams";
      license = lib.licenses.mit;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

in
if stdenvNoCC.isAarch64 && stdenvNoCC.isDarwin then
  darwinDerivation
else if stdenvNoCC.isx86_64 && stdenvNoCC.isLinux then
  linuxDerivation
else
  throw "rusty-teams: unsupported platform ${stdenvNoCC.hostPlatform.system}"
