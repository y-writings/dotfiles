# nix/home/files

このディレクトリ配下の一部設定ファイルは、Home Manager の
`mkOutOfStoreSymlink` を使って参照しています。

## なぜ out-of-store symlink を使うのか

対象ツール（例: エディタやキーバインド管理ツール）は、実行中に設定ファイルを書き換えることがあります。
`source = ./...`（in-store）で管理すると、Nix store 上の読み取り専用ファイルになるため、
ツール側での更新が失敗します。

そのため、このリポジトリでは「ツール側更新を許容する」ことを優先し、
out-of-store symlink を採用しています。

## トレードオフ

- メリット: ツール側の設定変更（GUI操作や自動更新）がそのまま反映される
- デメリット: ローカル checkout パス（`paths.dotfilesRoot`）への依存が発生する

これは意図的な設計上のトレードオフです。

## 運用方針

- 再現性は `paths.dotfilesRoot` を含む `paths` を明示設定することで担保する
- 「ツール側で更新される可能性があるファイル」は out-of-store を維持する
- 完全な読み取り専用で問題ないファイルのみ in-store 管理を検討する

## herdr の状態を Zed Terminal Threads に表示する

macOS の Home Manager が `org.nix-community.home.herdr-title-sync` を登録します。
既存の Zed の `terminal_init_command` は、作業ディレクトリのハッシュを使う設定のまま利用できます。
neo と studio は `dotfiles-private` の `nix/home/programs/zed/settings.json` でこの項目を指定しています。

```json
{
  "agent": {
    "terminal_init_command": "herdr --session \"zed-$(pwd -P | shasum -a 256 | cut -c1-24)\""
  }
}
```

`$XDG_CONFIG_HOME/herdr/sessions/zed-*/herdr.sock` の各セッションを独立して扱います。
`XDG_CONFIG_HOME` を変更している場合は、Zed から起動する herdr と Home Manager で同じディレクトリを使います。
セッション内の全ワークスペースからエージェントを集約し、現在のワークスペースの名前をタイトルに使います。
承認待ちを優先して表示し、同時に実行中のエージェントがいればその件数も表示します。

| 状態 | 表示例 |
| --- | --- |
| 実行中 | `⠋ studio: gh-terraform · 2 running` |
| 承認待ち | `! studio: gh-terraform · Blocked` |
| 完了 | `✓ studio: gh-terraform · 20:42:06` |
| 前日以前の完了 | `✓ studio: gh-terraform · 12/04 20:42` |

herdr 0.9.5 の `agent.list` では `idle` または `done` で、その遷移の `state_change_seq` と
`completion_seq` が一致した場合に完了と判定できます。`done` は依頼の成功を保証するものではありません。
初回観測時にすでに完了していた場合やポーリングの中断中に完了した場合は、検出時刻を `~` 付きで表示します。
通常の完了時刻にも約1秒の観測遅延があります。確認済みになっても、同じ完了遷移の時刻は保持します。
完了したエージェントが別の処理を始めるか終了すると、その完了表示は消えます。
観測時刻は `$XDG_STATE_HOME/herdr/title-sync/` に保存し、同期プロセスの再起動時に同じソケットと遷移に限って復元します。

0.9.5 の `events.subscribe` は Python で接続を保持して受信できました。`pane.agent_status_changed` は
登録済みのペイン ID を要求し、履歴の再生もないため、新規ペインや再接続を含めて約1秒ごとに `agent.list` を取得します。
スピナー表示中はキャッシュした状態を使って200ミリ秒ごとにタイトルを更新します。
プラグインの `startup` は一度だけ実行される初期化処理です。常駐プロセスは Home Manager の LaunchAgent が監督します。

`client.window_title.set` は、その herdr サーバー内で foreground に選ばれたクライアントに送られます。
Zed の表示上で非アクティブなスレッドでも、そのセッションの対象クライアントには送信できます。
同じ作業ディレクトリから複数の Zed スレッドを開くとセッションを共有するため、全クライアントのタイトルの同時更新は保証されません。
同期中は既定の `{hostname}: {workspace}` に状態を付けます。タイトルの状態表示が不要になったときや同期の終了時は、可能な範囲で `client.window_title.clear` により `ui.window_title` に戻します。
LaunchAgent は強制終了後に再起動し、その時点の状態からタイトルを再同期します。

### テストと実機確認

```sh
python3 -B -m unittest discover -s nix/home/files/herdr -v
```

Darwin では `nix build .#checks.aarch64-darwin.herdr-title-sync` でもテストできます。
neo と studio では、Nix 適用後に `launchctl print "gui/$(id -u)/org.nix-community.home.herdr-title-sync"` で PID を確認し、同じ設定を再適用して PID が維持されることを確認します。
別プロジェクトの Zed スレッドを開いたまま、非アクティブなスレッドで実行中、承認待ち、完了の各表示を確認します。
完了したペインを確認しても時刻が維持されることと、最後のエージェントを終了すると通常タイトルに戻ることも確認します。

## wake-check

この構成を適用した各 Mac で、Home Manager が GUI ログイン時に
`org.nix-community.home.wake-check` を起動します。ログイン前の起動処理は記録しません。

- 起動直後と macOS のスリープ復帰通知を受けた直後は、5 分間、約 3 秒ごとに記録します。
- 通常は 5 分ごとに記録します。復帰通知を受けると待機を打ち切り、再び集中記録します。
- 保存先は各ユーザーの `~/Library/Logs/wake-check/wake-check-YYYY-MM-DD.log` です。
  最終更新から 7 日以上経過した日別ログを削除します。外部には送信しません。
- CPU 使用率と RSS の上位プロセス、Spotlight・Siri などの関連プロセス、圧縮メモリ、
  スワップ使用量・増減、各 en インターフェースのリンク状態と IPv4 の有無を記録します。
  引数、SSID、IP アドレスは記録しません。リンク状態と外部への疎通は別です。

`start` はエージェントの起動、`wake` は復帰通知、`burst` は集中記録、`periodic` は通常記録です。
スワップの in/out は前回の記録からの累計です。復帰時はスリープ前の時間も含むため
`interval` と合わせて確認します。

```sh
launchctl print "gui/$(id -u)/org.nix-community.home.wake-check"
tail -n 60 "$HOME/Library/Logs/wake-check/wake-check-$(date +%F).log"
```

リポジトリのルートで `nix build .#checks.aarch64-darwin.wake-check` を実行すると、
実機の構成を切り替えずに通知プログラムのビルドと記録処理のテストができます。
