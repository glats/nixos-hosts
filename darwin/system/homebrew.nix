_: {
  homebrew = {
    enable = true;

    onActivation = {
      autoUpdate = true;
      upgrade = true;
      cleanup = "uninstall";
    };

    caskArgs.appdir = "/Applications";
    global.brewfile = true;

    brews = [
      "llmfit"
      "glow"
      "Gentleman-Programming/tap/gga"
      "age"
      "gitleaks"
      "trufflehog"
    ];
    taps = [
      "Gentleman-Programming/tap"
      "anomalyco/tap"
    ];
    casks = [
      "microsoft-edge"
      "google-chrome"
      "clipy"
      "ghostty"
      "xquartz"
      "stats"
      "caffeine"
      "meld"
      "macfuse"
      "key-codes"
      "equinox"
      "brave-browser"
      "macpacker"
      "microsoft-teams"
      "handbrake-app"
      "zoom"
      "drawio"
      "losslesscut"
      "kitty"
      "tigervnc"
      "claude"
      "betterdisplay"
      "bruno"
      "openlogi"
      "sloth"
      "anomalyco/tap/hex"
    ];
  };
}
