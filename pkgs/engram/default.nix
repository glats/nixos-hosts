{
  lib,
  buildGoModule,
  go_1_27,
  engram-src,
}:

(buildGoModule.override { go = go_1_27; }) {
  pname = "engram";
  version = engram-src.rev or "unstable";

  src = engram-src;

  subPackages = [ "cmd/engram" ];

  vendorHash = "sha256-7A9V3N9QNd/YXLKqhS4Mx6NrRu2d26B/IPVJHx9snK4=";

  doCheck = false;

  meta = with lib; {
    description = "Persistent memory system for AI coding agents";
    homepage = "https://github.com/Gentleman-Programming/engram";
    license = licenses.mit;
    platforms = [
      "x86_64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
    maintainers = [ ];
  };
}
