# Crest fork の運用

`ageha734/Crest` のデフォルトブランチは `fork-ci`。本家に提出するコードは `crest-browser/Crest:main` から機能ブランチを切る。

| ブランチ | 用途 |
| --- | --- |
| `ageha734/Crest:main` | 本家の `main` と同じコミットを指すミラー |
| `ageha734/Crest:fork-ci` | fork 用の Actions、運用手順、検証済みの変更を管理 |
| `ageha734/Crest:fix/…` など | fork 内で検証し、そのまま本家へ送る機能ブランチ |

## 機能ブランチを作る

fork を `origin` にしたローカルリポジトリで実行する。

```bash
git fetch https://github.com/crest-browser/Crest.git refs/heads/main
git switch -c fix/my-change FETCH_HEAD
# 変更をコミットした後
git push -u origin fix/my-change
gh pr create --repo ageha734/Crest --base fork-ci --head fix/my-change
```

fork 内の PR の差分と CI を確認する。本家の更新を取り込むときは本家の `main` から取り込む。fork 内の PR で **Update branch** を押すと、`fork-ci` の履歴が機能ブランチに入る。

## 本家の Draft PR を作る

1. [Create upstream draft PR](https://github.com/ageha734/Crest/actions/workflows/fork-upstream-pr.yml) の **Run workflow** を開く。
2. **Use workflow from** は `fork-ci`。ここで選ぶのは Action の定義を読むブランチ。送信元は fork 内の **PR 番号**から決まる。翻訳 PR の例は `1`。
3. **Create the upstream draft** をオフにして実行し、実行結果の **Summary** で比較リンクと差分ファイル数を確認する。
4. fork 内の PR のタイトル・本文を本家の読者向けに整え、同じ番号で **Create the upstream draft** をオンにして再実行する。投稿先は `crest-browser/Crest:main`。タイトル・本文は投稿時点の fork 内 PR からそのまま引き継ぐ。作成した Draft PR のリンクが Summary に表示される。対応する PR が開いていれば既存のリンクを返す。投稿モードでは、新規・既存のどちらも fork 内の PR に `upstream-linked` と `upstream-pr-<本家のPR番号>` の両ラベルを付ける。

送信元にブランチ名を入力する欄はない。`main`、`fork-ci`、別の fork のブランチは受け付けない。fork 専用 CI の履歴・ファイルが混ざった場合は本家の `main` からブランチを作り直し、機能コミットだけを cherry-pick して fork 内に新しい PR を作る。プレビューと投稿は機能ブランチのコードを実行しない。

## 本家の PR にレビュー修正を反映する

指摘された箇所を元の機能ブランチで修正・検証し、同じブランチへ push する。fork 内の PR と本家の PR の両方にコミットが反映される。レビューへの返信とスレッドの解決は本家の PR で行う。

## 毎時の同期

[Maintain Crest fork](https://github.com/ageha734/Crest/actions/workflows/fork-maintenance.yml) が毎時17分（UTC、JST ともに毎時17分）に起動する。**Run workflow** から手動でも実行できる。GitHub の混雑時は開始が遅れることがある。

1. リポジトリ全体で `ci.yml`、`content-filter.yml`、`release.yml`、`update-feeds.yml` を無効化し、`fork-validation.yml` が有効であることを確認する。`main` への push は製品ビルドやリリースを開始しない。`fork-ci` の検証と Chromium の定期バージョン確認は継続する。新しい上流ワークフローにビルドや公開が追加されたときはこの対象も見直す。
2. 本家に新しいコミットがあれば、fork の `main` を同じ SHA へ fast-forward する。履歴が分岐した場合は停止する。
3. `fork-ci` に未反映なら fork 内に `main → fork-ci` の同期 PR を1件作る。次回以降、必須チェックが成功しマージ可能になった時点でマージする。最新の `main` を取り込み済みなら、同期 PR は作成しない。
4. 同期 PR では、取り込むコミットが本家の `main` に含まれることをチェックする。通常の機能 PR には個別の DCO とリリースノート検査を適用する。
5. 本家でマージした結果が `fork-ci` に入ったら、上流 PR 番号のラベル、機能ブランチ、先端 SHA が一致する fork 内 PR に上流 PR へのリンクを残して閉じる。Squash と Rebase でも上流のマージ結果を使って判定する。同期が未完了、上流が未マージ、または機能ブランチに追加コミットがある場合は開いたままにする。GitHub がすでにマージ済みと認識した PR は対象外。

競合時は `fork-ci` から解消用ブランチを作り、そこに `main` をマージして解消し、`fork-ci` 宛てに PR を出す。ミラーの `main` は競合解消に使わない。同期が止まった理由は実行ログと同期 PR で確認できる。

## Environments と資格情報

[Settings → Environments](https://github.com/ageha734/Crest/settings/environments) で次の2つを設定する。どちらも **Deployment branches and tags** を **Selected branches and tags** にし、ブランチ `fork-ci` だけを許可する。秘密値は Environment secrets に登録する。

| Environment | 設定 | 用途 |
| --- | --- | --- |
| `fork-maintenance` | Variable `FORK_SYNC_CLIENT_ID`、Secret `FORK_SYNC_PRIVATE_KEY` | 同期専用 GitHub App の Client ID と PEM 秘密鍵。書き込みが必要なときだけ短命のトークンを発行 |
| `upstream-pr` | Secret `UPSTREAM_PR_TOKEN` | 本家の公開リポジトリに PR を提出できるユーザーのトークン。投稿時だけ使用。プレビューは自動の読み取りトークンで実行 |

同期用 GitHub App は `ageha734/Crest` のみにインストールし、Repository permissions は **Contents: Read and write**、**Workflows: Read and write**、**Pull requests: Read and write** とする。Workflows 権限は、本家が更新したワークフローファイルを含むコミットをミラーに取り込むために使用する。[Rulesets](https://github.com/ageha734/Crest/settings/rules) の **Protect main** の Bypass list にその App だけを **Always allow** として追加する。**Protect fork-ci** では App にも PR と必須チェックを適用する。毎時の自動運用には、`fork-maintenance` で毎回の手動承認が発生しない設定が必要になる。

本家への投稿用トークンは、fork だけにインストールした同期 App のトークンとは別に用意する。公開 OSS に外部コントリビューターとして提出する場合は、有効期限を設定した classic PAT の `public_repo` が選択肢。組織のトークン制限がある場合は、プレビューの比較リンクから自分の GitHub セッションで提出できる。`upstream-pr` には投稿前の Environment 承認を設定できる。
