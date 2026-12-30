{
  description = "solved-rubik: Odin + raylib (Emscripten/WASM) Rubik's cube navigator";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
    in {
      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.odin pkgs.emscripten pkgs.gnumake pkgs.git pkgs.bun ];
          shellHook = ''
            export EM_CACHE="$PWD/.cache/emscripten"
          '';
        };
      });
    };
}
