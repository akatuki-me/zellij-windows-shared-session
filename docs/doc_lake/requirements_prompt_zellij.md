# Windows / iPhone ターミナル同期 要件プロンプト

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | requirements_prompt_zellij.txt |
| 原本SHA256 | C6803CB3B13160617D55B9CE2C8E7CB288DD7F41C52EFB3B54596F5333259118 |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキストのみ |
| 取得時損失 | なし |
| 変換時除外 | 原文の口語反復と言い回しは要件箇条書きへ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | 生の要件原文であり、解決策選定前の要求と期待体験を示す | 高 |
| 不変条件 | `Windowsネイティブ`、`WSLを使わない`、`PowerShell優先`、`iPhoneはTermius想定` が強い制約 | 高 |
| 重要要求 | `PC/iPhone どちらからもセッションを作成・接続できること` と `孤児化回避` がコア | 高 |
| UX要求 | 「普通にターミナルを立ち上げて同期される」体験を志向している | 高 |
| 後続DP | `ローカルにウィンドウが残る` を must とするか、handoff 前提で良いかが主要分岐 | 高 |
| UXメタファー | ユーザーが想起した理想体験は Claude Code の remote control（ローカル実行＋リモート操作・監視） | 高 |
| 実プロジェクト着地 | 調査後に Zellij v0.44.0 + Tailscale + broker 構成が採用された。本文書は選定前の生要件 | 高 |

## 概要

Windows ローカルのネイティブ環境を本体とし、iPhone からターミナルレベルで同じ作業状態へ接続したい、という生の要件メモ。実装手段は未確定で、体験要件と制約を短文で列挙している。

## 要件一覧

- セッションはすべて Windows PC 上に存在する
- PC / iPhone のどちらからでも複数セッションを作成できる
- PC / iPhone のどちらからでも既存セッションへ接続できる
- iPhone 側クライアントは Termius 想定
- WSL は使わず、Windows ネイティブ環境を優先する
- 可能なら PowerShell を既定シェルにしたい
- 体験として「普通のターミナルを開いたら同期されている」に近づけたい
- セッションを見失わず、孤児状態にしたくない

## 想定ユーザーストーリー

### PC 起点

- PC で複数セッションを立ち上げて作業する
- 退勤後は iPhone から同じセッションへ入り、翌日まで作業を継続する

### iPhone 起点

- iPhone から新しいセッションを立ち上げて準備する
- 後で PC 側からそのセッションを拾い、同じコンテキストで作業を再開する

## 体験面の強い要求

- セッションが残っている限り、ローカル側に対応するウィンドウが存在していてほしい
- スマホから立てたセッションでも、PC 側で見失わないことを重視している
- モバイル側とローカル側でできるだけ同質な操作感を望んでいる

## 後続で検証すべき論点

- 同時接続を許可するのか、handoff 前提でよいのか
- 「ローカルにウィンドウが残る」を must とするか、nice-to-have とするか
- Termius 固定か、ブラウザや別クライアントの許容余地があるか
- 到達経路を LAN 直、VPN、公開 SSH のどれで設計するか

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 要件一覧 | wh_entity__windows_shared_terminal_acceptance.md | Windows native / PowerShell / PC+iPhone 双方向 / same-session return の受入核 |
| 想定ユーザーストーリー | wh_entity__windows_shared_terminal_acceptance.md | PC 起点・iPhone 起点の代表シナリオ |
| 体験面の強い要求 | wh_entity__windows_shared_terminal_acceptance.md | 孤児化回避と同質操作感の要求 |
| 後続で検証すべき論点 | （未WH化） | 比較検討時点の未決論点として lake に保持 |
