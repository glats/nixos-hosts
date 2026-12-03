{ inputs }:
import ../../../linux/home/shared-modules.nix { inherit inputs; }
++ [
  ../../../linux/home/suites/sonicde
]
