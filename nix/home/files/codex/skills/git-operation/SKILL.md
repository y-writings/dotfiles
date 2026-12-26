---
name: git-operation
description: Git コマンドの実行前に Codex のルールで承認の要否を判定する。
---

# Git 操作

対象は `workdir` で指定し、コマンドを連結しない。
実行予定の引数をそのまま渡し、1 コマンドずつ判定する。

```sh
python3 -I ~/.codex/skills/git-operation/scripts/check.py git status
```

- `allow` は依頼範囲内で追加確認なしに実行する。
- `prompt` はコマンド・理由・対象・影響を示し、本人の承認を一度だけ求める。
  承認画面を優先し、恒久許可は勧めない。
- `unmatched` は引数を含めて参照のみと判断できる場合に限り、依頼範囲内で追加確認なしに実行する。
  変更を伴う場合や判断に迷う場合は `prompt` と同様に扱う。
- `forbidden` や判定エラーでは実行しない。承認や実行拒否を迂回しない。

reflog の閲覧には `git reflog show`、
origin の同名ブランチへの通常 push には `git push-origin [branch]` を使う。
