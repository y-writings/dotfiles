# 操作方針

## Git・GitHub 操作

すべての Git コマンドは実行前に `$git-operation` で判定する。スキルが使えなければ実行しない。

GitHub CLI の認証状態は `gh-auth-status` で確認する。

GitHub の参照には専用の `gh` サブコマンドを優先し、必要な情報を取得できない場合に限り `gh api` を使う。
GitHub Actions のジョブログは `gh run view --job <job-id> --log` で取得する。

## Nix

`nix build` による検証には `nix-build-check` を使う。

## ダウンロード

Hugging Face には `hf download`、GitHub Releases には `gh release download` を使う。

## Docker

ローカルの Docker Compose 操作には `compose-local` を使う。
動作確認用のコンテナは `compose-local up --build` で起動する。
`-p`、`-f`、`--env-file`、`--profile` はサブコマンドの前に指定する。
作業先は `workdir` で指定し、できるだけ環境変数の前置やリダイレクトを避けて単独で実行する。
検証用のコンテナとボリュームは削除してよい。
コンテナレジストリへの push は行わない。

## Terraform

AI は IaC の開発・保守と `plan` による差分確認までを担当する。
開発用を含むすべての `init`、実環境や state の変更・移行、運用対象の切り替えは手順の提示にとどめ、実行は人間に任せる。
ルールが適用されるよう、作業先は `-chdir` を使わず `workdir` で指定する。
