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

- 起動時の `start` と復帰時の `wake` から 5 分間は約 3 秒おきに詳細を記録します。
  通常の詳細記録（`periodic`）は 5 分おきです。
- 常駐プログラムが約 3 秒おきにシステムのスワップ累計を読みます。
  前回の読み取りからの入出力合計が平均 16 MiB/s 以上になると、その場で
  `swap` を記録します。集中記録（`burst`）は最後の超過から 60 秒間、
  起動・復帰後の残り時間が長ければその間続きます。終了時に通常記録に戻ります。
- 保存先は各ユーザーの `~/Library/Logs/wake-check/wake-check-YYYY-MM-DD.log` です。
  最終更新から 7 日以上経過した日別ログを削除します。外部には送信しません。
- CPU 使用率と RSS の上位プロセス、Spotlight・Siri などの関連プロセス、
  各 en インターフェースのリンク状態と IPv4 の有無も記録します。
  引数、実行ファイルのパス、SSID、IP アドレスは記録しません。

### ログの読み方

次は説明用の抜粋です。各ブロックのメモリ値は採取時点、スワップとプロセス I/O は
ひとつ前の詳細記録からの差分です。復帰時はスリープ時間も含みます。
検知直後の差分には直前の通常時間帯も含まれるので、次の 3 秒間と区別します。

```text
2027-01-01 12:00:00 JST periodic
pressure=normal
swap interval=300.000s in=6.00MiB out=0.00MiB
bytes footprint/compressed/read/write
app=Editor.app sum=90000000/0/8192/0 51=80000000/0/8192/0 52=10000000/0/0/0

2027-01-01 12:00:03 JST swap
pressure=warn
swap interval=3.000s in=32.00MiB out=25.00MiB
bytes footprint/compressed/read/write
app=Editor.app sum=99000000/4096/0/8192 51=89000000/4096/0/8192 52=10000000/0/0/0
```

- `pressure` はカーネルのメモリプレッシャー（normal、warn、critical）です。
  `swap` は `vm_stat` と同じページ累計の差にページサイズを掛けた値、
  `compressor` は圧縮データが占めるページの合計です。1 MiB は 1,048,576 バイトです。
- ログインユーザーの PID ごとに Physical Footprint、タスクの圧縮メモリ、
  読み取り、書き込みの順にバイト数を並べます。圧縮メモリは圧縮対象の論理量で、
  Footprint と重なるため足しません。読み書きは `proc_pid_rusage` の
  `ri_diskio_bytesread` と `ri_diskio_byteswritten` の差です。
  SSD の物理 I/O やアプリ別のスワップ量、カクつきの原因は特定できません。
- `sum` は外側の .app 名でまとめた合計で、内側の Helper も含みます。
  それ以外はプロセス名を使います。空白などはパーセント符号化します。
  同名の別アプリはまとまり、バンドル外の子プロセスは別集計になることがあります。
- `?` は取得不能、`+` は一部だけの合計です。権限不足や初回、
  PID の再利用、カウンター減少時は該当する差分を出しません。
  終了済みのプロセスは追跡できません。各 PID の採取時刻にはわずかなずれがあります。

```sh
launchctl print "gui/$(id -u)/org.nix-community.home.wake-check"
tail -n 60 "$HOME/Library/Logs/wake-check/wake-check-$(date +%F).log"
```

リポジトリのルートで `nix build .#checks.aarch64-darwin.wake-check` を実行すると、
実機の構成を切り替えずに通知プログラムのビルドと記録処理のテストができます。

### 起動元と作業ディレクトリを比べる

詳細記録の `origin` 行は `PID=親PID/短いプロセス名/作業ディレクトリ番号` です。
同じ時刻の `app=` 行にある PID と照合します。

- 同一ユーザーの一覧で、開始時刻を再確認できたプロセスを載せます。
  親の終了や PID 再利用、権限不足などで確認できない値は `?` です。
  PID 1 は親の終了後に引き取った可能性があるため、起動元には使いません。
  現在の親子関係から、すでに終了した中継プロセスは復元できません。
- 名前はカーネルの短いプロセス名（最大 15 バイト）です。
  英数字と `._-` 以外を含む場合は `?` にします。引数や環境変数は読みません。
- 作業ディレクトリはデバイス、ファイル番号、世代番号の組を同じ採取内だけで
  連番に置き換えます。元の番号やパスはログに残しません。
  ほかの時刻の同じ番号は別のディレクトリかもしれません。
  番号だけなら、採取時に OS が返した絶対パスのデバイス番号とファイル番号が
  保持中のディレクトリと一致しています。番号に続く記号は次の意味です。
  - `!` はパスが見つからず、`*` は同じパスが別の対象を指しています。
    どちらも再確認で結果が一致したときだけ付きます。
  - `?` は権限不足や確認中の変化などで照合できなかった場合です。
    番号自体が取れない場合や時間切れの場合は `?` だけを記録します。

照合は採取時点の観測です。起動時のパスや削除の履歴は追跡しません。
パスが見つからないことだけでプロセスが不要かどうかは判断できません。

以下は説明用の合成例です。読みやすくするため `origin` 行を分けています。
実際の名前は実行ファイルやバージョンによって変わります。

```text
2027-01-01 12:00:03 JST burst
origin 10=?/.herdr-wrapped/1 11=10/zsh/2 12=11/codex/2
origin 20=?/zed/1 21=20/codex-acp/3 22=21/codex/3
origin 30=20/nixd/3 31=30/nixd-eval/3 40=20/nixd/4 41=40/nixd-eval/4
app=herdr sum=100/0/0/0 10=100/0/0/0
app=zsh sum=20/0/0/0 11=20/0/0/0
app=codex sum=130/0/0/0 12=60/0/0/0 22=70/0/0/0
app=Zed.app sum=250/0/0/0 20=200/0/0/0 21=50/0/0/0
app=nixd sum=220/0/0/0 30=100/0/0/0 40=120/0/0/0
app=nixd-eval sum=170/0/0/0 31=80/0/0/0 41=90/0/0/0
```

PID 12 は zsh 経由で herdr に、22 は codex-acp 経由で Zed につながります。
nixd の 30 と評価用の 31 はディレクトリ 3、40 と 41 は 4 を共有しています。
リポジトリのルートから次を実行すると、指定した名前の一番近い親
（自身を含む）に、各 PID の Footprint を 1 回だけ加算します。

```sh
awk -v roots=.herdr-wrapped,zed,nixd \
  -f nix/home/files/wake-check/footprint.awk \
  "$HOME/Library/Logs/wake-check/wake-check-$(date +%F).log"
```

例では herdr が 180 B、Zed が 320 B、nixd は 30 が 180 B、40 が 210 B です。
アプリ合計や CPU 表の値は足しません。指定名をたどれない PID は集計外です。
`+` はグループ内に Footprint の欠測がある場合、`?` は全件欠測の場合です。
