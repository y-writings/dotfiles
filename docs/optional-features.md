# Optional Features

一部のアプリは既定で無効化されており、`~/.config/nix/user.toml`（または `lib.mkDarwinSystem`）の `enabledInstallFeatures` に追加して次回の rebuild で導入します。許可される名前は `nix/install-features.nix` と一致します。

| Feature          | 内容                                         | 補足                                        |
| :--------------- | :------------------------------------------- | :------------------------------------------ |
| `productivity`   | Rize (`rize`)                                | -                                           |
| `ai-development` | Ollama (`ollama-app`) と Codex (`codex-app`) | `codex` を含まなくても Codex アプリを入れる |
| `codex`          | Codex (`codex-app`)                          | -                                           |
| `lm-studio`      | LM Studio (`lm-studio`)                      | -                                           |
| `masapps`        | Mac App Store の Kindle と Klack             | -                                           |
| `tailscale`      | Tailscale Standalone (`tailscale-app`)       | VPN 設定・認証は導入後にアプリから実施      |

既存の feature を残したまま追記してください。無効化して rebuild すると、`cleanup = "zap"` に従いアプリと関連設定が削除対象になります。未知の名前は評価時に拒否されます。

```toml
enabledInstallFeatures = ["productivity", "tailscale", "lm-studio"]
```
