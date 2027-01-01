{
  fetchurl,
  installShellFiles,
  lib,
  mise,
  stdenvNoCC,
}:

let
  version = "2026.12.23";
in
# Sigstore requires TLS 1.3 on macOS (jdx/mise#16410).
lib.warnIf (lib.versionAtLeast mise.version version)
  "nixpkgs now provides mise ${mise.version}. Restore programs.mise.package = pkgs.mise and remove the temporary pin."
  (
    stdenvNoCC.mkDerivation {
      pname = "mise";
      inherit version;

      src = fetchurl {
        url = "https://github.com/jdx/mise/releases/download/v${version}/mise-v${version}-macos-arm64.tar.gz";
        hash = "sha256-XINcDz5XBQgZgatOYOtTp9/poWyStj8xCa81wQtUzK8=";
      };

      nativeBuildInputs = [ installShellFiles ];
      # Keep the upstream Mach-O signature intact.
      dontFixup = true;
      installPhase = ''
        install -Dm755 bin/mise "$out/bin/mise"
        mkdir -p "$out/lib/mise"
        touch "$out/lib/mise/.disable-self-update"
        installManPage man/man1/mise.1

        export HOME="$TMPDIR"
        bin/mise completion bash > mise.bash
        bin/mise completion fish > mise.fish
        bin/mise completion zsh > _mise
        installShellCompletion --bash mise.bash --fish mise.fish --zsh _mise
      '';

      meta = {
        mainProgram = "mise";
        platforms = [ "aarch64-darwin" ];
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
        inherit (mise.meta) license;
      };
    }
  )
