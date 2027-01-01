{
  description = "Toilet Hacker — high-performance native iOS Hacker News client";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          name = "toilet-hacker-dev";

          packages = with pkgs; [
            xcodegen
            swiftformat
            swiftlint
            just
            python3
            sqlite
          ];

          shellHook = ''
            echo "Toilet Hacker dev shell ready (xcodegen, swiftformat, swiftlint, just, sqlite)"
          '';
        };
      });
    };
}
