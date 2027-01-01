{
  description = "Toilet Hacker - high-performance native iOS Hacker News client";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    vesnik = {
      url = "github:nklmilojevic/vesnik";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, vesnik }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f {
        pkgs = import nixpkgs { inherit system; };
        vesnikPkg = vesnik.packages.${system}.default;
      });
    in
    {
      devShells = forAllSystems ({ pkgs, vesnikPkg }: {
        default = pkgs.mkShellNoCC {
          name = "toilet-hacker-dev";

          packages = (with pkgs; [
            xcodegen
            swiftformat
            swiftlint
            just
            python3
            sqlite
          ]) ++ [
            vesnikPkg
          ];

          shellHook = ''
            echo "Toilet Hacker dev shell ready (xcodegen, swiftformat, swiftlint, just, sqlite, vesnik)"
          '';
        };
      });
    };
}
