# 操作方針

## 本番ディレクトリ

Full Access を含むすべての権限モードで、`~/production` とその配下への読み書きを禁止する。
一覧取得、検索、存在確認、アクセス拒否のテストも行わない。ホーム全体の探索を避け、検証には `~/workspace` 配下のダミーを使う。

## Git・GitHub 操作

すべての Git コマンドは実行前に `$git-operation` で判定する。スキルが使えなければ実行しない。

GitHub CLI の認証状態は `gh-auth-status` で確認する。

## Nix

`nix build` による検証には `nix-build-check` を使う。

## ダウンロード

Hugging Face には `hf download`、GitHub Releases には `gh release download` を使う。

## Docker

ローカルの動作確認には `docker compose up --build` を使い、検証用のコンテナとボリュームは削除してよい。
コンテナレジストリへの push は行わない。

## Terraform

AI は IaC の開発・保守と `plan` による差分確認までを担当する。
開発用を含むすべての `init`、実環境や state の変更・移行、運用対象の切り替えは手順の提示にとどめ、実行は人間に任せる。
ルールが適用されるよう、作業先は `-chdir` を使わず `workdir` で指定する。
