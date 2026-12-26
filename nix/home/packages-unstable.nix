{ pkgs }:
with pkgs;
[
  # lsp server
  bash-language-server
  biome
  gopls
  tombi
  markdown-oxide
  lua-language-server
  typescript-language-server
  pyright
  yaml-language-server
  nixd
  terraform-ls
  # tools
  actionlint
  ast-grep
  awscli2
  bash
  bashly
  bat
  betterleaks
  ccusage
  claude-code
  cloc
  codex
  colima
  commitlint
  curl
  delta
  devcontainer
  difftastic
  docker-buildx
  docker-client
  docker-compose
  docker-credential-helpers
  dockerfile-pin
  dust
  eza
  fd
  fish
  ghq
  git
  git-wt
  gitleaks
  (google-cloud-sdk.withExtraComponents [
    google-cloud-sdk.components.cloud-run-proxy
  ])
  herdr
  huggingface-cli
  img2pdf
  jjui
  jq
  jujutsu
  lazydocker
  lefthook
  macmon
  markdownlint-cli2
  neovim
  nil
  # Use pre-2.35 flake source handling until Mic92/nix-update#692 ships.
  (nix-update.override { nix = nixVersions.nix_2_34; })
  nixfmt
  opencode
  pi-coding-agent
  pik
  pinact
  postgresql
  prettier
  ripgrep
  tldr
  tree
  trivy
  yamlfmt
]
