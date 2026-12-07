{
  lib,
  buildGoModule,
  gentle-ai-src,
  go,
}:

assert lib.versionAtLeast go.version "1.25.10";
(buildGoModule.override { inherit go; }) {
  pname = "gentle-ai";
  version = "5.2.0";

  src = gentle-ai-src;

  subPackages = [ "cmd/gentle-ai" ];

  vendorHash = "sha256-3C03I5Xt+eT73LUTJ4tUXR1h6J4U6e8EI5iXFCZt/0w=";
  ldflags = [
    "-s"
    "-w"
    "-X main.version=5.2.0"
  ];

  meta = with lib; {
    description = "AI ecosystem configurator with persistent memory and ODD workflow";
    homepage = "https://github.com/Gentleman-Programming/gentle-ai";
    license = licenses.mit;
    platforms = [
      "x86_64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
    maintainers = [ ];
  };
}
