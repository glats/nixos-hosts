{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:

buildNpmPackage (finalAttrs: {
  pname = "archify-skill";
  version = "3.3.5";

  src = fetchFromGitHub {
    owner = "tt-a1i";
    repo = "archify";
    tag = "v${finalAttrs.version}";
    hash = "sha256-rJXjW2LITWJIToZsDeKgWZUXdbKPsLjlPyCbOYSjhuo=";
  };

  sourceRoot = "source/archify";
  npmDepsHash = "sha256-BNJ/DjqkzGcP7kYOiY0PxZhkFd16opf8k4zHS+5DYTs=";
  dontNpmBuild = true;

  installPhase = ''
    mkdir -p "$out"
    cp -r ./. "$out/"
  '';

  meta = with lib; {
    description = "Pinned, runnable Archify agent skill";
    homepage = "https://github.com/tt-a1i/archify";
    license = licenses.mit;
    platforms = platforms.all;
  };
})
