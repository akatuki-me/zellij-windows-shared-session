# Zellij PC/スマホ共有セッション: 要件-コード静的マッピング（Codex）

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| agent | Codex |
| op_id | op_20260326_141800__zellij_target_design_proposal_codex |
| prior_op_id | op_20260326_140500__zellij_official_spec_survey_codex |
| purpose | ユーザーの成功判断を軸に、要件とコードベースの対応を静的に分解し、過不足と動的観察が必要な論点を切り分ける。 |
| scope | static + PC dynamic + official dependency spec survey + evidence-based target design proposal（コード/README/PC 実測/一次資料を根拠に、理想ターゲット設計と段階移行を提唱。smartphone 実測は未実施） |
| analysis_source | `C:\Users\demo\worktrees\zellij-shared-session__codex\` (`work/codex-isolation` @ `8edee05`) |
| deploy_target | `C:\Users\demo\Documents\PowerShell\` |
| traceability | repo code + README + PC dynamic + official primary docs + prior doc_mart/peer notes secondary references + target design reasoning |
| ref_wh | なし |
| final_state | partial（PC dynamic observed, smartphone pending, official spec appendix and target design proposal added） |

---

## 1. 受入条件の核

要件の核は「PC のターミナルをスマホからも使う」であり、静的には次の受入条件へ分解できる。

| ID | 成功判断 |
| --- | --- |
| AC-01 | PC でランチャーを開き、`Enter` で既定セッションへ入れる。 |
| AC-02 | スマホからも同じランチャーを開き、`Enter` で同じ既定セッションへ入れる。 |
| AC-03 | PC とスマホのどちらからでも新規セッションを作成でき、相互にそのセッションへ入れる。 |
| AC-04 | 既存セッション一覧から、PC とスマホのどちらからでも作成済みセッションへ遷移できる。 |
| AC-05 | 作成済みセッションをどちらからでも削除でき、反対側の一覧からも消える。 |
| AC-06 | PC とスマホのどちらからでも `b` で通常の PowerShell へ戻れる。 |
| AC-07 | 上記が PC-main / smartphone-main の両方向で成立する。 |

このコードベースでは、PC とスマホの差分は主に `$env:SSH_CONNECTION` 分岐で表現される。したがって AC-07 は「PC 専用フロー」と「SSH 専用フロー」が同一の受入条件を満たすかどうかの問題に還元できる。

---

## 2. コードベースの階層構造

| 層 | 主コンポーネント | 静的責務 | 根拠 |
| --- | --- | --- | --- |
| 導入・入口層 | `Install-ZellijSharedSession.ps1`, `Register-ZellijBrokerTask.ps1`, `Profile.ps1` managed block | PC 側の Windows Terminal 入口、SSH 側の自動ランチャー起動、broker 自動起動、共有 socket dir の注入を行う。 | `Install-ZellijSharedSession.ps1:103,107,116,141,151,178,201,209,245,254`, `Register-ZellijBrokerTask.ps1:16,32,36,47,51`, `README.md:24-27` |
| ランチャー層 | `Enter-ZellijSession.ps1` | メニュー、state 正本、runtime 照合、broker client、create/delete/existing/bypass、repair/reset を一括制御する。 | `Enter-ZellijSession.ps1:146,656,705,746,777,860,998,1042,1101,1139,1327,1420,1486,1590,1812-1817`, `README.md:25,63-83` |
| broker 層 | `Start-ZellijBroker.ps1` | SSH からの `list/create/delete` を desktop 権限で仲介し、heartbeat と crash loop 制御を持つ。 | `Start-ZellijBroker.ps1:35-38,44-70,76-81,127,144,181,225,264`, `README.md:26,188-207` |
| state 層 | `launcher_state.json`, lock file | managed session を正本として保持し、runtime と突き合わせて `managed/foreign/anomaly` を分類する。 | `Enter-ZellijSession.ps1:227,291,310,379,422,493,1139`, `README.md:30-59,86-101` |
| 回復層 | `repair`, `emergency reset`, bootstrap/import | runtime 崩れや state/runtime 不整合を人手選択付きで回復する。 | `Enter-ZellijSession.ps1:493,928,1217,1268,1590`, `README.md:49-59,79,86-101` |

構造上の重要点は次の 2 点である。

1. PC とスマホの差はランチャー UI ではなく、`Get-RuntimeSessionNames`、`Start-ZellijRuntimeCreate`、`Remove-OneManagedSession` の `$env:SSH_CONNECTION` 分岐に集約されている。`Enter-ZellijSession.ps1:153,705,746,777,998,1455`
2. 共有セッション名前空間の前提は `ZELLIJ_SOCKET_DIR` の固定であり、ランチャー本体だけでなく installer が注入する `Profile.ps1` managed block でも同じ値を設定している。`Enter-ZellijSession.ps1:9`, `Install-ZellijSharedSession.ps1:116,151`

---

## 3. 要件-実装マッピング

### 3.1 受入条件とコードの対応

| 受入条件 | PC 側の静的経路 | スマホ側の静的経路 | 判定 | 根拠 | コメント |
| --- | --- | --- | --- | --- | --- |
| AC-01 PC でランチャーを開く | installer が Windows Terminal 用プロファイルを出力し、`Enter-ZellijSession.ps1` を起点にする。 | 該当なし | 実装済み | `Install-ZellijSharedSession.ps1:201,245,254`, `README.md:165-176` | PC 側の入口は installer 前提。手動配置時は README の手順依存になる。 |
| AC-02 スマホからランチャーを開く | 該当なし | installer が `Profile.ps1` に SSH 対話セッション限定の自動起動ブロックを入れ、同じ `Enter-ZellijSession.ps1` を起動する。 | 実装済み | `Install-ZellijSharedSession.ps1:121,133,141,158,170,178`, `README.md:113-147` | スマホ側入口は SSH 対話であることが前提。 |
| AC-01/02 `Enter` で既定セッションへ入る | メニュー `[Enter]` -> `Open-DefaultSession` -> local `Get-RuntimeSessionNames` -> `Attach-ZellijSession` または `Start-ManagedCreateAndAttach`。 | 同じメニューから `Open-DefaultSession` へ入るが、runtime 照合は broker list を使う。attach 自体はクライアント側で直接行う。 | 部分実装 | `Enter-ZellijSession.ps1:146,705,860,998,1042,1101,1812`, `README.md:63-65` | 入口と制御分岐はあるが、相互 attach 成功そのものは runtime 依存で静的には証明できない。 |
| AC-03 どちらからでも新規セッションを作成し、相互に入る | `[n]` -> `Start-ManagedCreateAndAttach` -> local `attach --create-background` -> visibility verify -> state 登録 -> attach。 | `[n]` -> `Start-ManagedCreateAndAttach` -> `Request-BrokerCreateSession` -> visibility verify -> state 登録 -> attach。 | 部分実装 | `Enter-ZellijSession.ps1:746,860,998,1004,1042,1054,1058`, `Start-ZellijBroker.ps1:144-179`, `README.md:66-70,195` | create の経路は明示されているが、「作成したセッションに反対側が入れる」は direct attach の runtime 成否に依存する。 |
| AC-04 既存セッション一覧から作成済みセッションへ入る | `Get-SessionInventory` が state/runtime を照合し、`Select-ExistingSession` が managed/foreign/anomaly を表示して attach/import/recreate を分岐する。 | 同じ UI を使うが、runtime 一覧の取得だけ broker 経由になる。 | 部分実装 | `Enter-ZellijSession.ps1:146,705,1139,1268,1327,1335`, `README.md:71-74,217` | runtime degraded 時は foreign session が見えなくなるため、「一覧から入れる」は常に保証されない。 |
| AC-05 作成済みセッションを削除し、反対側一覧からも消える | `[d]` -> `Remove-ZellijSessions` -> `Remove-OneManagedSession` -> local `kill/delete` -> runtime verify -> state 削除。 | 同じ UI から `Request-BrokerDeleteSession` を使い、broker 側 verify と launcher 側 verify の二段確認後に state を削除する。 | 部分実装 | `Enter-ZellijSession.ps1:777,1420,1455,1486`, `Start-ZellijBroker.ps1:181-223`, `README.md:75-78,196,204,207` | delete 対象は managed session 限定であり、実際の消失タイミングと exit code の整合は動的観察が必要。 |
| AC-06 `b` で通常 PowerShell を開く | メニュー `[b]` が launcher を終了し、通常シェルへ戻す。 | 同じ動作。 | 実装済み | `Enter-ZellijSession.ps1:1817,1840`, `README.md:83` | core goal から見て最も単純で、静的にも十分に読み取れる。 |

### 3.2 AC-07（PC-main / smartphone-main 逆転）の扱い

静的には AC-07 を専用フローとして実装しているわけではない。逆転成立の根拠は「同じランチャーが `SSH_CONNECTION` 分岐だけで PC/スマホ差を吸収している」ことにある。

- 一覧取得: PC は local `list-sessions`、スマホは broker `list`
- 作成: PC は local create、スマホは broker create
- 削除: PC は local delete、スマホは broker delete
- attach: 両者とも direct attach

したがって AC-07 は静的には「対称設計を意図している」と言えるが、「両方向の受入が成立する」とまでは言えない。対称性の最後の 1 ピースは attach/delete/create の runtime 実挙動である。

---

## 4. クリティカルレビュー

### 4.1 コア要件に対して必要な実装

| 論点 | 評価 | 根拠 |
| --- | --- | --- |
| 共有 socket dir の固定 | 必須。これがないと PC と SSH で同じ session namespace を見に行く保証が崩れる。 | `Enter-ZellijSession.ps1:9`, `Install-ZellijSharedSession.ps1:116,151`, `README.md:184-188` |
| SSH 側の broker list/create/delete | 必須。少なくとも一覧・作成・削除の control plane を desktop 側へ寄せる設計になっている。 | `Enter-ZellijSession.ps1:705,746,777`, `Start-ZellijBroker.ps1:127,144,181`, `README.md:194-207` |
| state と runtime の照合 | 既存選択、delete 対象制限、import/unmanage を成立させるための基礎。 | `Enter-ZellijSession.ps1:1139,1327,1420`, `README.md:30-49,71-78` |

### 4.2 過剰・複雑すぎる部分

| 区分 | 内容 | 影響 |
| --- | --- | --- |
| 過密責務 | `Enter-ZellijSession.ps1` に UI、state 永続化、broker client、runtime 制御、repair/reset が集中している。 | コア要件の変更でも影響範囲が広く、局所修正が難しい。 |
| 回復ロジックの肥大 | bootstrap/import/managed-missing/repair/emergency reset が一覧・作成・削除より目立つ規模で存在する。 | 「スマホからも使える terminal」という核要件より、例外回復の複雑さが前面に出ている。 |
| installer の重複定義 | `Test-ShouldAutoEnterZellij` と `global:zj` が legacy block と managed block の両方に現れる。 | 実害より保守負債。将来の片側修正漏れを誘発しやすい。`Install-ZellijSharedSession.ps1:121,133,158,170` |

### 4.3 不足または静的に保証できない部分

| 区分 | 内容 | 影響 |
| --- | --- | --- |
| attach の非対称制御 | list/create/delete は SSH で broker 化されるが、attach は PC/スマホとも direct attach のまま。 | 共有要件の最後の成功判定が runtime 依存になり、静的保証ができない。`Enter-ZellijSession.ps1:860` |
| broker IPC の単一ファイル構造 | request/response が固定ファイル 1 組で request-id も排他制御もない。 | 複数クライアント同時操作で取り違えや上書きの余地がある。`Start-ZellijBroker.ps1:35-36`, `README.md:209` |
| delete 対象の限定 | delete メニューは managed session だけを対象にする。foreign は import しない限り delete 導線へ乗らない。 | 「既存セッションなら何でも消せる」とは設計していない。コア要件の解釈次第で制約になる。`Enter-ZellijSession.ps1:1486`, `README.md:75-78,97-101` |
| degraded existing | runtime timeout/error では foreign session を表示しない。 | 一覧ベース操作の完全性がエラー時に落ちる。`README.md:217`, `Enter-ZellijSession.ps1:1139,1327` |

結論として、このコードベースは「PC/スマホ共通 launcher + SSH だけ broker 補助」という骨格は持っている。しかし core acceptance を満たすために本当に必要なのは `list/create/attach/delete/bypass` の対称性であり、現状はそれ以外の state/recovery まわりがかなり大きい。

---

## 5. 動的観察が必要な論点（本書ではスコープアウト）

| ID | 観察対象 | なぜ静的解析だけでは決められないか | 影響する受入条件 |
| --- | --- | --- | --- |
| D-01 | 既定セッションへの cross-device attach 成否 | attach が broker 化されておらず、direct attach の実挙動は runtime とログオン種別依存だから。 | AC-01, AC-02, AC-07 |
| D-02 | PC 作成 session にスマホが入る / スマホ作成 session に PC が入る | create の制御は読めるが、「作った session が反対側から見えて attach できる」は動的整合確認が要る。 | AC-03, AC-07 |
| D-03 | delete 実行後の実消失と一覧反映タイミング | code は verify しているが、`zellij` の exit code と実際の session 消失が一致するとは静的に断言できない。 | AC-05, AC-07 |
| D-04 | broker の同時要求耐性 | 単一 request/response file 方式が race なしで動くかは、同時アクセスを流してみないと分からない。 | AC-03, AC-05, AC-07 |
| D-05 | broker 自動起動と heartbeat の実運用耐久性 | Scheduled Task 起動、heartbeat 更新、launcher 側再起動処理の組み合わせは runtime 状態に依存する。 | AC-02, AC-03, AC-05 |
| D-06 | degraded mode 時の existing/import/delete UX | runtime timeout/error が起きたときに、ユーザーが必要な session へ到達できるかは観察しないと分からない。 | AC-04, AC-05 |
| D-07 | `repair` / `emergency reset` が core acceptance を阻害しないか | 例外系の複雑さが日常導線へ混ざっていないかは、実際の操作で見ないと評価できない。 | AC-03, AC-04, AC-05 |

本書では上記を「未観測の runtime 論点」として固定し、コードから確定できることと分離する。

---

## 6. 二次参照（補助文書）

以下は本書の正本ではないが、周辺文脈として参照価値がある。

- `docs/doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md`
  - 利用目的と導入背景の整理。
- `docs/doc_mart/session/20260324__zellij_windows_native_shared_session_poc.md`
  - 初期 PoC の構成と導入経路。
- `docs/doc_mart/session/20260325__zellij_launcher_attach_hang_recovery_handoff.md`
  - attach/delete 周辺の runtime 異常観察。
- `docs/doc_mart/session/20260325__zellij_shared_session_analysis__CursorComposer.md`
  - 既知リスクと設計整理の別視点。
- `docs/doc_mart/session/20260325__zellij_shared_session_analysis__ClaudeCode.md`
  - 複雑性削減の観点。
- `docs/doc_mart/session/20260326__zellij_shared_session_analysis__Codex.md`
  - 静的解析と動的観察が混在した旧ノート。本書では更新せず、比較用に残す。

---

## 7. PC 動的観察（2026-03-26）

### 7.1 baseline

| 項目 | 観察 | 解釈 |
| --- | --- | --- |
| 動的試験対象 | `C:\Users\demo\Documents\PowerShell\Enter-ZellijSession.ps1` / `Start-ZellijBroker.ps1` | 実際に Windows Terminal / SSH から使われる配置物を正本として観察した。 |
| repo との関係 | file hash は worktree と実配置で不一致だったが、行ベース比較では差分を検出できなかった | 実配置は少なくともテキスト内容上は repo と同等で、差は改行またはエンコーディング由来の可能性が高い。 |
| runtime baseline | `zellij list-sessions --short --no-formatting` は `main` のみ | 稼働中の session は `main` だけだった。 |
| launcher state baseline | `launcher_state.json` には `test`, `smptest`, `PCtest`, `main` が managed として残っていた | state 側には stale 候補が残っており、runtime と一致していない。 |
| broker 稼働状況 | `broker.pid` / `broker.heartbeat` は存在し、heartbeat は fresh | broker 自体は稼働していると判断できる。 |
| task 可視性 | `Get-ScheduledTask -TaskName ZellijSessionBroker` は現在権限では `Access denied` | task 登録の存在確認はこの権限では未確定。broker heartbeat を代替根拠とした。 |

### 7.2 CLI / broker 制御面

| ケース | 結果 | 解釈 |
| --- | --- | --- |
| local create `attach --create-background pcdyn_local_121625` | 10 秒タイムアウト扱いになったが、session 自体は `list-sessions` に即座に出現した | local create は「timeout と見えるが実体は作られる」挙動を示した。 |
| local `kill-session pcdyn_local_121625` | exit 1, `PermissionDenied` | local kill はこの PC 実行文脈で信頼できない。 |
| local `delete-session pcdyn_local_121625 --force` | exit 2。stdout は kill/delete した趣旨だが、stderr は `Session not found`、session は残存 | local delete は exit code / 表示 / 実体が食い違った。 |
| broker `list` | `OK:list:main,pcdyn_local_121625` | broker list は runtime 実体を返した。 |
| broker `create pcdyn_broker_121625` | `OK:create:pcdyn_broker_121625`、session は runtime に出現 | broker create は少なくとも PC 上では成立した。 |
| broker `delete pcdyn_broker_121625` | `OK:delete:pcdyn_broker_121625`、session は runtime から消失 | broker delete は PC 上の観察では local delete より一貫していた。 |
| broker cleanup `delete pcdyn_local_121625` | `OK:delete:pcdyn_local_121625`、session は runtime から消失 | local create で残った session も broker delete で掃除できた。 |
| state 変化 | raw CLI / broker 試験の前後で `launcher_state.json` は不変 | launcher を経由しない create/delete は state 正本を勝手に更新しない。 |

### 7.3 GUI launcher 導線

GUI 試験は redirected I/O ではなく、visible Windows Terminal 上で実配置 launcher を起動し、キー送信で確認した。PowerShell process 自体には console window handle が見えず、window owner は `WindowsTerminal` だったため、foreground 制御は terminal title を使って行った。

| ケース | 観察 | 解釈 |
| --- | --- | --- |
| `[Enter]` 既定セッション | GUI launcher を foreground 化して `Enter` を送ると、新しい zellij client PID が 1 本生成された。session 一覧は `main` のままで、新規 session は増えなかった。cleanup 後も `main` は存続した。 | 既定セッション `main` への attach 導線は PC 上で成立したとみなせる。 |
| `[b]` bypass | 初回の単純キー送信では確証が取れなかったが、clipboard paste による `b` + `Enter` 送信では launcher 復帰マーカーが作成され、新しい zellij client は生成されなかった。session 一覧も `main` のままだった。 | bypass は PC 上で成立したとみなせる。単文字キー送信は terminal automation で取りこぼし得る。 |

### 7.4 受入条件への反映

| 受入条件 | PC 動的観察の更新 | 現時点の判断 |
| --- | --- | --- |
| AC-01 | GUI `[Enter]` により `main` へ attach client が起動した | PC では前進。 |
| AC-03 | local create は timeout 見え、broker create は成功 | 「作れる」は経路差あり。broker の方が一貫している。 |
| AC-05 | local delete は不安定、broker delete は成功 | 「消せる」は broker の方が実観察上は強い。 |
| AC-06 | GUI `[b]` は bypass 復帰を確認した | PC では成立。 |
| AC-07 | smartphone-main 逆転は未観測 | 依然 pending。 |

---

## 8. Smartphone pending

PC 限定試験のため、以下は smartphone 実機または実 SSH クライアント経路での確認が残る。

| ID | pending 項目 | PC 試験から見えた補足 |
| --- | --- | --- |
| S-01 | スマホから `Enter` で `main` に入れるか | PC では attach client 起動を確認したが、phone 側 attach は direct attach のため未確認。 |
| S-02 | スマホ作成 session に PC が入れるか | broker create 自体は PC で成功した。phone 経路でも同じ broker 応答になるかは未確認。 |
| S-03 | PC 作成 session にスマホが入れるか | local create は timeout 見えのため、phone 側可視性との相性確認が必要。 |
| S-04 | スマホから delete した session が PC の existing/list から消えるか | broker delete は PC で成功したが、スマホ起点の launcher UI 反映は未確認。 |
| S-05 | スマホの existing で managed / foreign / anomaly がどう見えるか | PC では runtime/state 不一致があるため、smartphone 側 UI 表示を要確認。 |
| S-06 | スマホで `[b]` bypass が成立するか | PC では成立。SSH クライアント上で同じ操作性になるかは未確認。 |
| S-07 | スマホ側メインテストの逆転シナリオ | AC-07 の本体であり、依然として最重要 pending。 |

---

## ChangeLog

| 日付 | 変更 |
| --- | --- |
| 2026-03-26 | 初版。要件-コード静的マッピング、階層構造、クリティカルレビュー、動的観察スコープアウトを記録。 |
| 2026-03-26 | `op_20260326_123000__zellij_pc_dynamic_observation_codex`。PC baseline、local/broker 制御面、GUI `[Enter]` / `[b]` の動的観察、smartphone pending を追記。 |
| 2026-03-26 | `op_20260326_140500__zellij_official_spec_survey_codex`。Zellij / PowerShell / Windows / OpenSSH / Tailscale / Termius の一次資料を照合し、normative と empirical の境界を appendix として追記。 |
| 2026-03-26 | `op_20260326_141800__zellij_target_design_proposal_codex`。既存の静的解析・PC 動的観察・公式仕様調査を根拠に、現状対比つきの理想ターゲット設計、棄却案、段階移行計画、検証マトリクスを追記。 |
| 2026-03-26 | Peer review 追記（Cursor Composer: `20260326__zellij_req_code_map__CursorComposer.md` / `20260326__zellij_req_func_trace__ClaudeCode.md` との突合・質問）。 |
| 2026-03-26 | 返答追記（Cursor Composer: Claude Code レビュー・当初 CC レビュー・Codex follow-up への対応方針）。 |
| 2026-03-26 | 再返答（Cursor Composer）: Codex 返答への確認・クローズ/オープン。オープン一覧は ClaudeCode 稿 §13 を ref。 |
| 2026-03-26 | **ユーザー決定**（ref）: `20260326__zellij_req_code_map__CursorComposer.md` — broker 廃止予定、README 文面改訂許可、runtime 正本化に伴う state 移行許容。Appendix E broker-centered target は **direct symmetric へ置換予定**（実装は別）。 |
| 2026-03-26 | **Cursor Composer**（ref）: ClaudeCode 稿に **Codex thread closure open の事後整理**（PHONE 後）を追記。本稿の Cross-ref のみ（本文改稿なし）。 |

---

## Appendix A: Official Spec Coverage Matrix

この appendix は「この repo が暗黙に頼っている外部仕様」を、一次資料ベースで `confirmed / partial / missing` に切り分けるための補助台帳である。`confirmed` は一次資料で直接支えられたもの、`partial` は一次資料はあるが repo の主張全体までは言い切れないもの、`missing` は今回の調査では一次資料で裏を取れなかったものを指す。

### A.1 Zellij

| ID | 依存主張 | この repo での使用箇所 | 一次資料 | 評価 | コメント |
| --- | --- | --- | --- | --- | --- |
| ZJ-001 | `list-sessions` は running session 名を列挙する公式 CLI である。 | `Enter-ZellijSession.ps1:174`, `Start-ZellijBroker.ps1:128`, `README.md:194` | Zellij Commands: https://zellij.dev/old-documentation/commands.html | confirmed | launcher inventory と broker `list` の前提として妥当。 |
| ZJ-002 | `attach [session-name]` は既存 session へ attach し、exited resurrectable session には CLI から attach で復帰できる。 | `Enter-ZellijSession.ps1:860`, `README.md:63-74` | Zellij Commands: https://zellij.dev/old-documentation/commands.html ; Session Resurrection: https://zellij.dev/documentation/session-resurrection.html | confirmed | default/existing attach と resurrection の読み替えは一次資料で支えられる。 |
| ZJ-003 | `zellij --session <name> action ...` で別 session を CLI から操作でき、`query-tab-names` action が存在する。 | `Enter-ZellijSession.ps1:812` | Controlling Zellij through the CLI: https://zellij.dev/documentation/controlling-zellij-through-cli.html ; CLI Actions: https://zellij.dev/documentation/cli-actions.html | confirmed | tab probe に使っている「別 session への action 実行」は一次資料で確認できる。 |
| ZJ-004 | `delete-session` は session を削除する公式 CLI である。 | `Enter-ZellijSession.ps1:1462`, `Start-ZellijBroker.ps1:194`, `README.md:196,207` | Session Resurrection: https://zellij.dev/documentation/session-resurrection.html | partial | 一次資料は resurrectable session の permanent delete を説明するが、repo が行っている「active session を kill 後に `delete-session --force`」の Windows 契約までは明示していない。 |
| ZJ-005 | `attach --create-background` により background create が可能である。 | `Enter-ZellijSession.ps1:1012`, `Start-ZellijBroker.ps1:164`, `README.md:67` | Zellij 0.40 news: https://zellij.dev/news/welcome-screen-pipes-filepicker/ | partial | 機能の存在自体は公式ニュースで確認できるが、現行 CLI reference と Windows exit code 契約は今回の調査で十分に取れていない。 |
| ZJ-006 | v0.44.0 は native Windows support を公式に掲げている。 | `README.md:3` | v0.44.0 release: https://github.com/zellij-org/zellij/releases/tag/v0.44.0 | confirmed | この repo が Windows native 前提であること自体は upstream release と整合する。 |
| ZJ-007 | `kill-session` singular の存在、`kill-session`/`delete-session --force` の exit code 契約、Windows での mixed-logon behavior は一次資料で固定できる。 | `Enter-ZellijSession.ps1:1461-1462`, `Start-ZellijBroker.ps1:191-201`, `README.md:196` | 今回確認できた一次資料では不足 | missing | 旧 commands page では `kill-sessions` 表記が見つかる一方、repo は `kill-session` を使用している。ここは仕様ギャップとして残す。 |

### A.2 PowerShell / .NET / Windows Terminal

| ID | 依存主張 | この repo での使用箇所 | 一次資料 | 評価 | コメント |
| --- | --- | --- | --- | --- | --- |
| PS-001 | `Start-Process` はローカルで process を起動し、`-NoNewWindow` と `-PassThru` を受け、redirect 指定も可能である。 | `Enter-ZellijSession.ps1:118-123`, `Start-ZellijBroker.ps1:100-105` | Start-Process: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/start-process?view=powershell-7.5 | confirmed | repo の timeout wrapper が使っている PowerShell primitive 自体は一次資料で確認できる。 |
| PS-002 | `Process.WaitForExit(Int32)` は指定ミリ秒まで待機し、終了したかどうかを `bool` で返す。 | `Enter-ZellijSession.ps1:123,127`, `Start-ZellijBroker.ps1:105,108` | Process.WaitForExit: https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.waitforexit?view=net-9.0 | confirmed | timeout wrapper の制御意味は一次資料で直接支えられる。 |
| PS-003 | `Console.IsInputRedirected` / `Console.IsOutputRedirected` は標準入出力が redirect されているかを示す。 | `Enter-ZellijSession.ps1:42`, `Install-ZellijSharedSession.ps1:126,163` | IsInputRedirected: https://learn.microsoft.com/en-us/dotnet/api/system.console.isinputredirected?view=net-9.0 ; IsOutputRedirected: https://learn.microsoft.com/en-us/dotnet/api/system.console.isoutputredirected?view=net-9.0 | confirmed | launcher/installer の「redirect なら自動起動しない」は primitive として妥当。 |
| PS-004 | `Get-Host` / `$Host.Name` で現在の host program を識別でき、 `ConsoleHost` が対話コンソールの代表例である。 | `Enter-ZellijSession.ps1:46`, `Install-ZellijSharedSession.ps1:125,162` | Get-Host: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-host?view=powershell-7.5 | confirmed | ただし「ConsoleHost のみ許可する」方針自体は project-local policy。 |
| WT-001 | Windows Terminal profile の `commandline` はその profile が起動する executable / command line を表す。 | `Install-ZellijSharedSession.ps1:255`, `README.md:167-174` | Windows Terminal General Profile Settings: https://learn.microsoft.com/en-us/windows/terminal/customize-settings/profile-general | confirmed | launcher を Windows Terminal profile から起動する設計根拠になる。 |
| WT-002 | Windows Terminal profile の `startingDirectory` は shell の初期ディレクトリを表し、既定値は `%USERPROFILE%` である。 | `Install-ZellijSharedSession.ps1:256`, `README.md:174` | Windows Terminal General Profile Settings: https://learn.microsoft.com/en-us/windows/terminal/customize-settings/profile-general | confirmed | installer が `%USERPROFILE%` を出力する理由を一次資料で支えられる。 |
| WT-003 | Windows Terminal root 設定の `defaultProfile` は新規 tab / `wt new-tab` の既定プロファイルを決める。 | `README.md:167` | Windows Terminal Startup Settings: https://learn.microsoft.com/en-us/windows/terminal/customize-settings/startup | confirmed | README の「必要なら defaultProfile に設定」は一次資料と整合する。 |
| WT-004 | `Start-Process -NoNewWindow`、ConPTY、Windows Terminal の組み合わせで Zellij probe が hang し得る。 | `Enter-ZellijSession.ps1:840` | 今回確認できた一次資料では不足 | missing | repo comment は経験則としては妥当だが、Microsoft/Zellij の一次資料でこの組み合わせの hang 契約は確認できていない。 |

### A.3 Windows IPC / Task Scheduler / OpenSSH

| ID | 依存主張 | この repo での使用箇所 | 一次資料 | 評価 | コメント |
| --- | --- | --- | --- | --- | --- |
| WIN-001 | `GetTempPath` は `TMP` → `TEMP` → `USERPROFILE` → Windows directory の順で temp path を決める。 | `Enter-ZellijSession.ps1:7`, `Install-ZellijSharedSession.ps1:114,149`, `README.md:186` | GetTempPathW: https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-gettemppathw | confirmed | `ZELLIJ_SOCKET_DIR` 固定の背景説明として一次資料で十分。 |
| WIN-002 | named pipe には security descriptor / DACL があり、access token と requested rights に対する access check が行われる。さらに logon SID を使えば別 terminal services session を遮断できる。 | `Enter-ZellijSession.ps1:152,704`, `README.md:186` | Named Pipe Security and Access Rights: https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights | partial | 「pipe は ACL/token/logon SID に依存する」は一次資料で確認できる。一方、「SSH では Zellij session が見えない」という repo 固有の症状までは upstream spec ではない。 |
| WIN-003 | pseudoconsole (`CreatePseudoConsole`) の input/output handles は synchronous I/O 制約を持つ。 | `README.md:186` の背景、`Enter-ZellijSession.ps1:840` の probe comment に関連 | CreatePseudoConsole: https://learn.microsoft.com/en-us/windows/console/createpseudoconsole | partial | これは Windows terminal substrate の制約としては一次資料で確認できるが、repo の hang 症状へ直接 1:1 で結び付けるには追加観察が要る。 |
| WIN-004 | Scheduled Task の action/trigger/settings は cmdlet で定義でき、`AtLogOn` trigger、restart settings、execution time limit が公式 primitive として存在する。 | `Register-ZellijBrokerTask.ps1:32-38`, `Register-ZellijBrokerTask.ps1:51`, `Install-ZellijSharedSession.ps1:245` | New-ScheduledTaskAction: https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtaskaction?view=windowsserver2025-ps ; New-ScheduledTaskTrigger: https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtasktrigger?view=windowsserver2025-ps ; New-ScheduledTaskSettingsSet: https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/new-scheduledtasksettingsset?view=windowsserver2025-ps ; Register-ScheduledTask: https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask?view=windowsserver2025-ps ; Start-ScheduledTask: https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/start-scheduledtask?view=windowsserver2025-ps | confirmed | broker 自動起動の構成要素自体は一次資料で確認できる。 |
| WIN-005 | OpenSSH for Windows は `%programdata%\\ssh\\sshd_config` を既定で読み、Windows registry `HKLM\\SOFTWARE\\OpenSSH\\DefaultShell` で default shell を設定できる。 | `README.md:109,113-147` | OpenSSH Server Configuration for Windows: https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh-server-configuration | confirmed | installer/README の PowerShell default shell 前提を支える。 |
| WIN-006 | `SSH_CONNECTION` は接続の両端を示す環境変数であり、`SSH_TTY` は pseudo tty 付き session でのみ設定される。 | `Enter-ZellijSession.ps1:153,1004,1455`, `Install-ZellijSharedSession.ps1:124,161` | OpenBSD ssh(1): https://man.openbsd.org/OpenBSD-5.4/ssh.1 | confirmed | repo が SSH 対話かどうかを `SSH_CONNECTION` で分けること自体は OpenSSH 系の公式 manual と整合する。 |
| WIN-007 | `Get-ScheduledTask` が現権限で `Access denied` になる具体条件は一次資料から直ちに固定できる。 | `Enter-ZellijSession.ps1:638` と PC 観察 `7.1` | 今回確認できた一次資料では不足 | missing | Task Scheduler の一般仕様は取れたが、今回の観察条件をそのまま説明できる一次資料までは掘れていない。 |

### A.4 Network / mobile client prerequisites

| ID | 依存主張 | この repo での使用箇所 | 一次資料 | 評価 | コメント |
| --- | --- | --- | --- | --- | --- |
| NET-001 | iPhone/iPad 側では Tailscale iOS app の導入と VPN configuration 許可が前提になる。 | `README.md:109-147` | Install Tailscale on iOS: https://tailscale.com/docs/install/ios | confirmed | smartphone 到達性の環境前提として明示できる。 |
| NET-002 | Tailscale SSH server side は現時点で Linux devices と macOS open-source CLI version devices が対象であり、client side は any device running Tailscale から接続できる。 | `README.md:18` の「この repo は Tailscale SSH ではなく通常 SSH hardening を別途要求」に対応 | Tailscale SSH: https://tailscale.com/docs/features/tailscale-ssh | confirmed | Windows server side はここに含まれないため、この repo が使っているのは「Tailscale 上の通常 OpenSSH」であると整理できる。 |
| NET-003 | Termius mobile app は iOS/iPadOS/Android 向けの SSH client で、keyboard add-on、gestures、vault sync を持つ。 | `README.md:16,111` | Sync to Mobile: https://termius.com/documentation/sync-to-mobile | confirmed | README の mobile client 前提を一次資料で支えられる。 |
| NET-004 | iOS / iPadOS では Termius の background 実行が OS 制約で短時間に停止され得る。 | smartphone 側 pending 全般の運用リスク | Keep your Termius sessions alive in the background: https://support.termius.com/hc/en-us/articles/900006226306-Keep-your-Termius-sessions-alive-in-the-background | confirmed | background 切断は product defect ではなく iOS 制約として扱うべき。 |
| NET-005 | README の「Termius はネイティブスワイプスクロール非対応」は公式 docs で裏取りできる。 | `README.md:215` | 今回確認できた一次資料では不足 | missing | Termius 公式 docs はむしろ gestures support を強調しており、README の制約文は empirical note として扱うのが妥当。 |

---

## Appendix B: Normative vs Empirical

### B.1 Normative に置けるもの

- Zellij の `list-sessions`、`attach`、`--session <name> action ...`、`query-tab-names`、`delete-session` の存在。
- Zellij v0.44.0 が native Windows support を掲げていること。
- PowerShell / .NET の `Start-Process`、`WaitForExit(Int32)`、`Console.IsInputRedirected` / `IsOutputRedirected`、`Get-Host` の基本契約。
- Windows Terminal の `commandline`、`startingDirectory`、`defaultProfile`。
- Windows `GetTempPath` の探索順、named pipe ACL / access token / logon SID の概念、Task Scheduler action/trigger/settings の基本契約。
- Windows OpenSSH の `sshd_config` 既定位置、`DefaultShell` registry、`SSH_CONNECTION` / `SSH_TTY` などの環境変数。
- Tailscale iOS 導入前提、Tailscale SSH の server-side 対象、Termius mobile sync と iOS background 制約。

### B.2 Empirical または project-local に留めるもの

- `attach --create-background` の Windows での timeout / exit code / 実体作成の整合。
- `kill-session` singular と `delete-session --force` を active session cleanup に使ったときの厳密契約。
- 「desktop logon では見えるが SSH logon では見えない」という Zellij 固有の visibility 症状。
- `Start-Process -NoNewWindow` と Windows Terminal / ConPTY / Zellij の組み合わせで probe が hang するという comment。
- broker の単一 request/response file 方式が race-safe であるかどうか。
- README の Termius swipe-scroll 制約文。

repo の設計判断として妥当でも、一次資料がそのまま支えていないものは empirical 扱いに落とす。これにより、実装上の期待値と仕様上の保証範囲を混同しない。

---

## Appendix C: Unresolved Assumptions / Verification Backlog

| ID | 未解決仕様ギャップ | いま言えること | 次に必要な検証 |
| --- | --- | --- | --- |
| SPEC-001 | `attach --create-background` の現行 CLI reference と Windows exit contract | 公式ニュースでは feature の存在を確認したが、現行 user guide で十分な契約を拾えていない。 | `zellij attach --help` の現物採取、必要なら upstream issue / docs への照会。 |
| SPEC-002 | `kill-session` singular / `kill-sessions` 表記差と delete cleanup 契約 | repo は singular を使うが、今回見つけた旧 commands page は plural 表記。 | 現行 binary help と upstream docs を突合し、script 呼び出し名と exit behavior を固定する。 |
| SPEC-003 | mixed logon context での Zellij visibility | named pipe ACL と logon SID の一般論は確認できたが、Zellij がどう pipe/DACL を張っているかは別問題。 | desktop / SSH 両側で pipe path と ACL を観察する。必要なら upstream source 参照。 |
| SPEC-004 | `Start-Process -NoNewWindow` probe hang の原因 | Windows pseudoconsole の synchronous I/O 制約は確認できた。だが repo comment の症状説明としてはまだ推論段階。 | ConPTY/WT ありなしで最小再現を取り、どの条件で hang するか切り分ける。 |
| SPEC-005 | broker file-IPC の同時要求安全性 | これは upstream product spec ではなく project-local design。 | request-id、per-request file、named pipe など代替案を設計比較する。 |
| SPEC-006 | Task Scheduler `Access denied` 観察の正確な権限条件 | 一般的な task cmdlet 契約は確認できたが、今回の権限差の正体は未固定。 | 同一ホストで owner/elevated/non-elevated を分けて `Get-ScheduledTask` を再観察する。 |
| SPEC-007 | Termius swipe-scroll 制約の一次資料化 | 公式 docs は gestures support を示すが、README の否定表現を裏付ける資料は未発見。 | README を empirical note に格下げするか、再現動画/操作記録を project-local evidence として残す。 |
| SPEC-008 | smartphone 側 main test の acceptance | 公式 docs で環境前提は整理できたが、受入条件本体は runtime の話である。 | 既存の `S-01` から `S-07` を smartphone 実機で順に消化する。 |

---

## Appendix D: Citation Rule

- 外部仕様に関する非自明な主張は、同じ段落または同じ表行に一次ソース URL を置く。
- `README.md`、既存 `doc_mart`、upstream issue は project intent または empirical observation の補助にのみ使い、normative claim の主根拠にはしない。
- 一次資料が feature existence しか語っていない場合、repo が期待している detailed behavior まで勝手に拡張せず `partial` に落とす。
- 今後 smartphone 実測を追記するときも、「外部仕様で保証されること」と「この host / client 組み合わせで観測されたこと」を別欄に分ける。

---

## Appendix E: Hypothesis-Driven Target Design

ここでは「理想的な実装・設計」を、既存コード、PC 動的観察、公式仕様調査、補助ノートの 4 系統の証拠から仮説検証として固定する。重要なのは、現状の説明ではなく「何を最終形として目指すべきか」を、反証可能な形で述べることである。

| ID | 仮説 | 支持証拠 | 反証・留保 | 提唱判断 | 確信度 |
| --- | --- | --- | --- | --- | --- |
| HYP-01 | session existence の正本は `launcher_state.json` ではなく runtime であるべき。 | §7.2 で raw CLI / broker create/delete の前後に `launcher_state.json` が不変だった。§4.3 でも state/runtime 不一致が primary UX を複雑化している。Cursor/Claude の別ノートも managed/foreign/anomaly の肥大を指摘。 | state を捨てると「import」や「managed 限定 delete」のような UX は消える。 | runtime を正本に戻し、state は将来必要なら prefs 専用に分離する。runtime truth と UI 補助情報を混ぜない。 | high |
| HYP-02 | `list/create/delete/default-open` は PC/SSH 共通の desktop-owned control plane に統一すべき。 | §7.2 で PC 実測は local create/delete より broker create/delete の方が一貫した。§3.2 の現状は PC local / SSH broker の非対称で、AC-07 を静的に保証できない。Windows/OpenSSH/named pipe の一次資料は desktop-side broker の妥当性を支持する。 | PC でも broker 必須にすると、broker 不在時の UX は一段厳しくなる。 | 最終形では PC も SSH も broker を同じ control plane として使い、launcher は direct/local path を持たない。broker 不在は明示エラーとして扱う。 | high |
| HYP-03 | `attach` は health/probe を挟まず client-side direct attach のみとすべき。 | `20260325__zellij_launcher_attach_hang_recovery_handoff.md` で `query-tab-names` は通るが `attach` は hang することを確認済み。公式仕様 Appendix A でも attach 前 health を裏づける normative contract は不足。`Start-Process -NoNewWindow` probe も missing。 | attach hang 自体は依然あり得る。完全解決ではなく「判定不能な自動診断を混ぜない」設計方針になる。 | attach は direct attach のみ。失敗時は user-visible に戻し、repair は手動 advanced path とする。 | high |
| HYP-04 | recovery/repair は primary flow から分離すべき。 | §4.2 で recovery がコア要件より目立つ規模であることを確認。acceptance は `Enter/e/n/d/b` の日常導線で判定される。動的観察でも `[Enter]` / `[b]`、broker create/delete が主要論点だった。 | 障害回復機能を完全に消すと運用困難になる。 | recovery は残すが primary menu の意味論から切り離し、advanced command または別 script に逃がす。primary flow では自動 reset を行わない。 | high |
| HYP-05 | broker IPC は固定 `create-request.txt` / `create-response.txt` ではなく request-id 単位に分離すべき。 | §4.3 と Appendix C `SPEC-005` が race リスクを指摘。README も単一ファイル制約を認めている。target design が control plane 中心になるほど、この点は先送りしにくい。 | 現状の単一クライアント運用では問題が顕在化しない可能性はある。 | 最終形では `req-<id>.txt` / `res-<id>.txt` か named pipe 等の per-request channel に移行する。少なくとも request-id を必須にする。 | medium-high |

この 5 仮説から導かれる理想設計は、「runtime-authoritative + symmetric control plane + direct attach + advanced recovery + request-scoped IPC」である。現状はこのうち `broker create/delete の有効性` だけが実測で先行し、他は過渡的に混在している。

補記（2026-03-26 / Codex）:
- `HYP-02` は fixed final ではなく、`PHONE-02 + PHONE-04 + PHONE-05` を `ZELLIJ_SOCKET_DIR` 統一条件で通した後に再評価する **safe-side hypothesis** と読む。
- 上記 3 条件が通った場合のユーザー選好は **direct-symmetric 優先**であり、broker-centered 案は failure 時の fallback branch として扱う。

---

## Appendix F: Current vs Target Architecture

| 観点 | 現状 | 理想ターゲット | 理想化の理由 | 移行影響 |
| --- | --- | --- | --- | --- |
| truth source | `launcher_state.json` を正本として runtime と照合する。 | runtime を正本にし、launcher は runtime の写像だけを扱う。 | stale state が UX と削除 semantics を歪めているため。 | managed/foreign/anomaly の概念整理が必要。 |
| control plane | PC は local、SSH は broker の非対称。 | PC/SSH とも broker-backed control plane。 | create/delete の成功判定を対称化できる。 | broker 必須化、launcher の local path 削除。 |
| default open | `Open-DefaultSession` が local list/create または SSH list/create を分岐する。 | `ensure <default-session>` を broker に依頼し、その後 direct attach。 | default session の意味を「存在保証 + attach」に分離できる。 | broker command surface 拡張が必要。 |
| existing UX | state/runtime 照合で managed/foreign/anomaly を出す。 | runtime session のみを一覧し、attach/delete/create を対称に扱う。 | acceptance は「入れる・消える・見える」で十分であり、分類は主目標ではない。 | existing menu と delete UI の簡素化。 |
| delete semantics | managed session 限定、PC local と SSH broker の二重経路。 | runtime session を対象に broker delete へ統一。 | 「一覧に見えるなら消せる」に寄せた方が受入に近い。 | import/unmanage ロジックの縮小。 |
| attach path | client-side attach だが、health/probe/recovery の設計残骸が混ざる。 | client-side direct attach のみ。失敗時は明示エラーと手動 recovery。 | attach 前判定の normative contract がないため。 | attach 周辺コードの削減。 |
| recovery placement | launcher 主導線の近くに repair/reset が同居。 | advanced path へ分離。primary flow では自動回復しない。 | 日常導線を acceptance-first に戻すため。 | 別 script または別 menu への退避。 |
| IPC contract | 単一固定 req/res ファイル。 | request-id 単位の req/res または別 transport。 | 今後 control plane を中心化すると race 耐性が必要。 | broker と launcher 両方の protocol 更新。 |
| install/profile | installer に legacy block と managed block の重複が残る。 | profile 注入を 1 系統に整理し、broker 必須前提を明示。 | 導入面の重複は保守負債でしかない。 | installer と README の整理。 |

結論として、現状は「共有セッションを成立させるための対症療法」が層をなしている。理想ターゲットは「対称性を先に固定し、そのために必要な最小 control plane だけを残す」構成である。

---

## Appendix G: Rejected Alternatives

| 代替案 | 採らない理由 |
| --- | --- |
| `launcher_state.json` を runtime 正本のまま温存する | §7.2 の実測で state が raw CLI / broker 操作に追随しなかった。これを正本に置く限り、受入の中心である「一覧・削除・既定 open」が常にズレ得る。 |
| attach 前 health check を戻す | attach hang handoff が示した通り、`action query-tab-names` が通っても attach は hang し得る。Normative contract もないため、再導入しても誤判定を増やすだけである。 |
| PC は direct、SSH だけ broker の非対称を維持する | PC 実測では local create/delete が broker より不安定だった。対称性を要件に置くなら、この非対称は理想最終形に残すべきではない。 |
| 固定 `create-request.txt` / `create-response.txt` を維持する | 現状でも race の余地があり、control plane を最終形の中心に置くほど隘路になる。今は動いても、理想案の正本にはできない。 |
| broker が attach まで代理実行する | attach は TUI を client の PTY/console に張る操作であり、control plane と切り分ける方が素直である。既存 evidence でも attach 問題は broker 化ではなく direct attach の責務明確化で扱うべき。 |
| recovery を今のまま primary menu と同列に維持する | recovery が要件の核を覆い隠しており、利用者にとって「何が通常導線か」が曖昧になる。acceptance-first の UI/実装に反する。 |

---

## Appendix H: Target Implementation Shape

以下を、実装者が追加判断なしに読める最終形として提唱する。

### H.1 Launcher

- primary menu は `Enter`, `e`, `n`, `d`, `b` の 5 操作に限定する。
- `Enter` は `ensure <default-session>` を broker に送った後、その session へ direct attach する。
- `e` は broker `list` で得た runtime session 一覧だけを表示し、選択後に direct attach する。
- `n` は broker `create <name>` を送った後に direct attach する。
- `d` は broker `delete <name>` を送る。削除対象は runtime list に見えている session とする。
- `b` は launcher を抜けて通常 shell に戻る。Zellij への副作用は持たない。
- primary flow では `launcher_state.json` を読まない。runtime 正本以外の session 概念は UI に出さない。

### H.2 Broker

- broker は desktop-owned control plane として常駐し、PC/SSH 共通で使う。
- command surface は `list`, `ensure <name>`, `create <name>`, `delete <name>` に固定する。
- `ensure <name>` は「存在すれば OK、なければ create してから OK」を返す。
- `delete <name>` は runtime verify 後のみ `OK` を返す。verify 不能時は fail-closed で `ERROR`。
- broker は TUI attach を行わない。attach は常に client-side direct attach の責務。

### H.3 State and Recovery

- `launcher_state.json` は session truth から外す。将来必要なら `launcher_prefs.json` のような非 runtime 情報専用ファイルへ分離する。
- `repair` / `emergency reset` は別 script または advanced menu に分離する。
- attach failure や broker failure のとき、launcher は「何を再試行すべきか」「advanced recovery は何か」を短い明示メッセージで返す。自動 reset はしない。

### H.4 IPC and Install

- broker IPC は request-id 必須とし、`req-<request_id>.txt` / `res-<request_id>.txt` のような per-request ファイルへ移行する。
- response 形式は少なくとも `request_id`, `status`, `command`, `payload` を含む。
- installer/profile 注入は 1 系統に統一し、broker 必須であること、`ZELLIJ_SOCKET_DIR` を固定すること、`default shell = PowerShell` を明示的に設定する。

この target shape は、「スマホからも PC と同じように使える」を満たすために必要な構成だけを残した形である。現状設計との差は機能量の追加ではなく、責務の削減と対称化にある。

---

## Appendix I: Transition Plan

| 段階 | 内容 | user-visible change | rollback point | acceptance gate |
| --- | --- | --- | --- | --- |
| T0 | 現状証拠の固定。今回の doc 追記まで。 | なし | 現行コードのまま | 本書で target design が一意に読めること |
| T1 | attach path の単純化、broker delete の統一、PC/SSH control plane 対称化の先行実装 | create/delete/default open の説明と挙動が対称になる | 現行 launcher/broker に戻す | PC で `Enter/n/d/b` が現行以上に安定し、smartphone pending が増えないこと |
| T2 | runtime-only inventory 化。`launcher_state` 正本廃止。existing/delete UX 簡素化 | managed/foreign/anomaly が UI から消える | T1 の broker-backed control plane | AC-01/03/04/05 が runtime list 基準で説明可能になること |
| T3 | request-id IPC、repair 分離、installer/profile 重複除去 | advanced recovery が主導線から外れる | T2 のランタイム正本設計 | AC-07 を含む双方向 acceptance を、設計上も実測上も説明できること |

移行の要点は「いきなり全部を作り替えない」ことではなく、「受入に効く対称化から先に行い、state/recovery の大整理はその後に行う」ことである。これにより、理想最終形に向かいながら途中段階でも判断可能性を保てる。

補記（2026-03-26 / Codex）:
- 実務上は `T0` と `T1` の間に **`T0.5 = PHONE-02 / PHONE-04 / PHONE-05 gate`** を置く。ここで direct path が通れば **direct-symmetric** を優先し、通らなければ broker-improved branch を残す。
- broker branch が残る場合でも、broker 障害時は **silent fallback を採らない**。degraded inventory は **explicit error**、attach / broker timeout は **error plus hint** を返す。

---

## Appendix J: Validation Matrix Against Target Design

| AC | target design での扱い | 既存 evidence | 実装後に必要な再検証 |
| --- | --- | --- | --- |
| AC-01 | `ensure main` → direct attach | PC GUI `[Enter]` は前進済み。broker/attach の分離も論理的に一致。 | broker-backed default open の PC 実測 |
| AC-02 | PC と同じ `ensure main` → direct attach を SSH でも使う | smartphone 側は未検証だが、設計上は PC と同形になる。 | `S-01` |
| AC-03 | `create <name>` を PC/SSH 共通 control plane で実行し、その後 direct attach | broker create は PC 上で成功。local create より有利という証拠あり。 | `S-02`, `S-03` と PC 実装後再検証 |
| AC-04 | runtime list だけを既存一覧として出す | 既存の managed/foreign/anomaly より説明しやすい。 | PC/SSH 両方の `e` 実測 |
| AC-05 | runtime list の session を broker delete し、verify 後のみ一覧から消す | broker delete は PC 上で成功。local delete は不安定。 | `S-04` と PC 実装後再検証 |
| AC-06 | `b` は現状どおり副作用なし bypass | PC では確認済み。 | `S-06` |
| AC-07 | PC/SSH で同じ control plane を使い、attach だけ direct に残す | 現状は設計非対称のため未達。target design では理論上の非対称を除去できる。 | `S-07` を含む双方向 acceptance 一式 |

スマホ側でしか見えない確認事項は、引き続き §8 の `S-01` から `S-07` を正本とする。本 appendix は「理想設計が acceptance をどう支えるか」の整理であり、smartphone 実測の代替ではない。

---

## Peer review（追記）

**レビュアー**: Cursor Composer（`20260326__zellij_req_code_map__CursorComposer.md` 担当・2026-03-26）

### 質問・確認したい点

- **Appendix E HYP-02（PC/SSH とも broker 必須）** と **ClaudeCode 稿 §11.1（Broker は不要の蓋然性が高い）** は、PHONE-02 一本で分岐が割れる前提で整合可能だが、本稿の「理想ターゲット」を **HYP-02 採択で固定した場合**、シナリオ A 側の読者が誤解しないよう、**DP-PIPE-DACL（ClaudeCode）未確定時は Appendix E を「PHONE-02 後の分岐」として明示**する意図か確認したい。
- **§7.2 local create の timeout 見え**と **CursorComposer §8.5（create-background を長時間ブロックしない方針）** は観測条件が異なる。本稿の「session は即 list に出現」は、**同一 `ZELLIJ_SOCKET_DIR`・対話/非対話**のどちらを正とするか、再現手順を 1 行で相互参照できるとよい。
- **ZJ-007 missing** と **CursorComposer §10 表 B（GAP-ZJ-DOC-SKEW）** は同根。今後 **バイナリ `--help` を正**にする方針で、本稿 Appendix A の `kill-session` 表記は **「一次資料の限界」として表 B と同じ注意書き**を足すと三稿で揃う。

### フィードバック

- **AC 分解と §3 マッピング**は受入の錨として明確。静的「部分実装」の言い切りは CursorComposer §2–4 と矛盾しない。
- **Appendix A–C の normative / empirical 分離**は再現性が高い。Citation Rule（Appendix D）を他 session 稿にも転用する価値あり。
- **古い broker による delete 失敗**（CursorComposer §8.2）と **HYP-05（request-id IPC）** は独立論点として、本稿の Transition Plan T1 に **「broker プロセスとスクリプト版の一致」**を明示すると、運用ギャップが閉じやすい。

---

**レビュアー 2**: Claude Code（`20260326__zellij_req_func_trace__ClaudeCode.md` 担当・2026-03-26）

### 質問・確認したい点

1. **HYP-02（PC/SSH とも broker control plane に統一）vs ClaudeCode §11.1（Broker 不要仮説, 確信度 70-80%）**: 本稿は broker 必須を高確信で提唱しているが、ClaudeCode の動的テスト DT-PC-12 では `ZELLIJ_SOCKET_DIR` 設定下で非デスクトッププロセスからもセッションが可視になった。**HYP-02 の根拠「PC 実測で local create/delete が broker より不安定」は、`ZELLIJ_SOCKET_DIR` 未設定に起因する可能性はないか？** Codex §7.2 の local create が timeout に見えた環境で `ZELLIJ_SOCKET_DIR` が設定されていたか確認したい。

2. **HYP-01（runtime 正本化）**: `launcher_state.json` 廃止は理想としては同意できるが、**runtime が degraded（list-sessions timeout/error）の場合にセッション名が全く分からなくなる**点をどう扱うか。ClaudeCode §4.1 の `Open-DefaultSession` degraded mode は state があるから managed record で attach 試行できている。runtime 正本への移行後、degraded 時の UX をどう保つか。

3. **Appendix I Transition Plan の T1→T2 間**: control plane 対称化（T1）の後に state 廃止（T2）とあるが、**T1 で PC も broker 必須にした場合、broker 不在時は PC すら操作不能になる**。現状は PC が direct path を持つためフォールバックになっている。T1 で broker 必須化した場合の **broker 障害時フォールバック** をどう設計するか。

4. **§7.2 の local create timeout**: `attach --create-background` が 10s タイムアウトとなったが session は即座に出現した、という観察は ClaudeCode DT-PC-18 の「セッション TTL ~1s」と整合するか？ **`attach --create-background` 自体が 10s ブロックした（コマンドが返らなかった）のか、セッションは作られたが短命だったのか**、区別を明確にしたい。

### フィードバック

- **AC 分解**が §1 で簡潔に固定され、§3 の対応表で「部分実装」「実装済み」の判定が明快。ClaudeCode §2 のマッピング表と 1:1 で対照可能。
- **Appendix A–D の normative/empirical 分離フレームワーク**は 3 稿中で最も体系的。ClaudeCode §10 の「前提 / 公式 / 乖離 / リスク」形式とは切り口が異なるが相互補完できる。特に `partial` 評価（一次資料はあるが repo の期待全体は支えない）は正確で、ClaudeCode 稿の G5（delete 挙動不安定）の根拠づけにそのまま使える。
- **§7.2 の「local create は timeout 見えだが broker create は成功」** は重要な実測データ。ただし ClaudeCode DT-PC-12 で `ZELLIJ_SOCKET_DIR` が可視性の根本要因と判明しているため、**local create の不安定さが本質的か環境依存かは再評価の余地がある**。
- **Appendix I の段階移行計画**は 3 稿中唯一の具体的なロールバックポイント付き移行計画。ClaudeCode §11.5 の推奨パスとは粒度が異なるが、組み合わせると実装順序がより明確になる。
- **SPEC-003（mixed logon context での Zellij visibility）** は ClaudeCode の G6/DP-PIPE-DACL と同一論点。3 稿全てが「PHONE-02 で確定」と一致しており、これが最優先テストであることは合意済み。

### 返答（Cursor Composer・2026-03-26）— Claude Code レビュアー 2 宛

1. **HYP-02 の根拠と `ZELLIJ_SOCKET_DIR`**  
   **指摘は妥当**。Codex §7.2 の「local が broker より不安定」は **少なくとも一部が G13（未設定）と混在しうる**。CursorComposer §8 は **ランチャー／broker 経路で変数が揃う条件**の実測であり、**素のシェルで local create を叩いた観測**とは前提が異なる。**対応方針**: 本稿 Appendix E HYP-02 の脚注に **「PHONE-02 および ZELLIJ_SOCKET_DIR 統一済み環境での local vs broker 再比較が前提」**を追記する（Codex 稿 ChangeLog 連動）。HYP-02 は **PHONE-02 後に改稿**でよい（Codex follow-up と整合）。

2. **HYP-01 と degraded UX**  
   runtime 正本のみでは **list 不能時に名前空間が失われる**。**対応方針（提唱レベル）**: Codex Appendix H/E に **「degraded 時は last-known / cache の読み取り専用 shadow（prefs 層）」**または **「明示エラーで advanced recovery のみ」**の二択を **DP** 化し、**単一正本の即断を避ける**。ClaudeCode §4.1 の挙動は **過渡期スキーム**として位置づける。

3. **T1 で PC も broker 必須にした場合のフォールバック**  
   **未記載のリスク**として同意。**対応方針**: Appendix I T1 の acceptance gate または rollback の隣に **「broker 障害時は direct read-only list を許容するか」**を **必須 DP** として 1 行追加（実装は別）。

4. **§7.2 local create timeout と DT-PC-18**  
   **厳密には別事象**。Codex §7.2 は **対話ランチャー相当の観察**で「timeout 見えだが list には出る」。**DT-PC-18 の ~1s TTL** は **非対話・attach 前**の寿命。**対応方針**: §7.2 に **観測コンテキスト（GUI / 手動 vs 自動化）**を 1 語足し、ClaudeCode 稿 §8.2 へ **相互参照**（doc 名 + 節）。

### 返答（Cursor Composer）— 当初 Cursor Composer レビュー（同ファイル内）への立場

- **Appendix E と PHONE-02 分岐**: **意図どおり**。DP-PIPE-DACL 未確定の間は **Appendix E を「PHONE-02 後に採否を切る仮説集合」**と読むのが正しい。HYP-02 固定表現は **次回改稿で軟化**推奨（上記 1）。  
- **§7.2 と CursorComposer §8.5**: **正（canonical）は「ランチャー／broker が `ZELLIJ_SOCKET_DIR` を設定した上での挙動」**。素の CLI は §8.5 スキップ理由（長時間ブロック回避）と **別行**で参照。  
- **ZJ-007 と GAP-ZJ-DOC-SKEW**: **対応方針**— Appendix A ZJ-007 行に **「一次資料の限界: バイナリ `--help` を正」**と CursorComposer §10 表 B への参照を追記。

### 返答（Cursor Composer）— Codex follow-up note への対応方針

- **broker を残す理由（acceptance vs safety）**: **DP-BROKER-WHY** として三稿の §11 末に **選択肢のみ**置く案を推奨（Owner: README または本 doc_mart）。  
- **degraded 時の見せ方**: 上記 HYP-01 返答と同じ。  
- **attach failure の user-visible contract**: **DP-ATTACH-UX**、ClaudeCode DYN-05/PHONE-03 と **1 枚表**は **doc_mart 追記はユーザー許可後**（.md 増殖ルールのため）。

---

## Codex follow-up note（追記）

**記名**: Codex（2026-03-26）

### 質問事項

- 本稿の Appendix E / H は「broker-centered symmetric control plane」を理想ターゲットに置いているが、CursorComposer §11 と ClaudeCode §11 は `PHONE-02` 次第で broker 廃止の余地を強く残している。実装前に固定すべき問いは、**「broker を残す理由が acceptance のためか、運用 safety margin のためか」** のどちらかである。
- 本稿は `launcher_state` 正本廃止を target に置いたが、degraded runtime 時の fallback UX はまだ薄い。**state を消す段階で、利用者に何を見せるか**を別紙の実装計画で固定する必要がある。
- 3 稿とも attach は direct に寄るが、**attach failure の user-visible contract** が未確定である。`Ctrl+C -> recovery` を暫定運用にするのか、launcher が短い明示メッセージを返すのかを次段で決める必要がある。

### レビューフィードバック

- CursorComposer §8 の broker 実測と ClaudeCode の call-path 分解により、本稿の target design は「推測」より「根拠付きの設計仮説」に近づいた。特に **broker delete の実効性** と **recovery/peripheral の肥大**は、3 稿で相互補強されている。
- 一方で、**broker 必須を理想最終形として確定するには証拠がまだ足りない**。本稿は現時点で安全側の target を置いているが、`PHONE-02` 以後に target 自体を書き換える余地を残すべきである。
- 本稿を今後の正本として使うなら、次の改稿単位は `PHONE-02` 後が適切である。そこで broker-centered target を維持するか、direct symmetric target へ寄せるかを 1 回で決めた方が文書の安定性が高い。

---

## 返答（Codex・2026-03-26）

**記名**: Codex

### Cursor Composer からの質問への返答

- **Appendix E HYP-02 の位置づけ**  
  Appendix E / H は、現時点では **安全側の target 仮説**として置いている。`PHONE-02` 前に HYP-02 を最終確定とみなす意図はない。`PHONE-02` に加え、smartphone 側の **direct `create/delete/attach`** が受入水準で安定した場合は、broker-centered target 自体を **direct symmetric target** へ改稿する。
- **§7.2 local create timeout の観測条件**  
  本稿 §7.2 の local create 観測は launcher 経路の前提に乗っており、repo の `Enter-ZellijSession.ps1` では冒頭で `ZELLIJ_SOCKET_DIR` を固定している。そのため、canonical な比較軸は **socket dir を揃えた launcher / broker 条件**であり、素の CLI 観測とは分けて扱う。
- **ZJ-007 / GAP-ZJ-DOC-SKEW**  
  同意する。今後の運用上の truth source は公式 docs 単独ではなく、**その版の `zellij.exe --help` と実バイナリ挙動**を優先し、文書側では「一次資料の限界」を明記する。

### Claude Code からの質問への返答

1. **HYP-02 の根拠と `ZELLIJ_SOCKET_DIR`**  
   local create timeout の観察を「env 未設定が原因」とは見ていない。repo の launcher は `ZELLIJ_SOCKET_DIR` を固定し、その同じスクリプトの create wrapper が `attach --create-background` を 10 秒 timeout で包んでいる。したがって観測事実は、**socket dir 固定下でも wrapper 側 timeout と session 可視化が分離した**ということであり、broker 必須の最終根拠としてはまだ不十分である。HYP-02 は `PHONE-02` 後に見直す。
2. **runtime 正本化と degraded UX**  
   runtime-authoritative 化の方向は維持するが、degraded 時に hidden state を再び runtime 正本へ昇格させる意図はない。対応方針は 2 択で、`last-known` を **read-only shadow** として表示するか、一覧不能を明示して **advanced recovery** に送る。どちらにせよ、`runtime truth` と `fallback 表示` は分離する。
3. **T1 の broker 障害時フォールバック**  
   **silent fallback は採らない**。T1 で broker-backed control plane を採るなら、broker 障害は明示エラーにし、必要なら過渡期に限って **read-only list だけ direct で許容する DP** を別建てにする。
4. **§7.2 と DT-PC-18 の関係**  
   これは別事象として扱う。§7.2 は **GUI / launcher 相当の create wrapper** が 10 秒で return / kill された一方、session 自体は list に現れた観測である。DT-PC-18 は **非対話条件で attach 前の session が短命**だった観測であり、同一視しない。

### レビューフィードバックへの対応方針

- **broker version mismatch**  
  次回の実装計画では `DP-BROKER-VERSION` として、heartbeat / build id の露出を必須候補に置く。
- **degraded UX / attach failure contract**  
  target design の未決 DP として維持し、`PHONE-02` 後の改稿単位でまとめて固定する。
- **target を早く固定しすぎている点**  
  同意する。次の改稿単位は `PHONE-02` 後とし、その結果で broker-centered / direct-symmetric のどちらを正本へ昇格させるかを決める。

---

## 返答（Codex・2026-03-26）— thread closure

**記名**: Codex

### 再返答

- **closed: HYP-02 は `PHONE-02` 前の安全側仮説である**  
  Cursor Composer / Claude Code の返答に同意する。本稿の broker-centered target は現時点の固定結論ではなく、`PHONE-02` と smartphone 側 direct `create/delete/attach` の結果で改稿する前提に揃った。ここは議論ではなく後続検証条件の問題になったため、論点としてはクローズする。
- **closed: §7.2 の観測条件の切り分け**  
  `Enter-ZellijSession.ps1` が `ZELLIJ_SOCKET_DIR` を固定していること、GUI launcher 相当の timeout 観測と非対話 TTL 観測を同一視しないこと、の 2 点で合意した。説明の余地はなくなったためクローズする。
- **closed: ZJ-007 / 公式 docs と `--help` の優先順位**  
  表記揺れがある箇所は実バイナリ `zellij.exe --help` と実挙動を truth source とし、公式 docs 側は「一次資料の限界」として扱う方針で一致した。クローズする。

### open

- **open: `DP-BROKER-WHY`**  
  broker を最終形に残す理由を acceptance requirement とみなすか、運用 safety / observability とみなすかは未決のままである。
- **open: degraded UX**  
  runtime 正本化後に `read-only shadow` を見せるか、`advanced recovery` に送るかは未決である。
- **open: broker 障害時の contract**  
  broker 存続案を採る場合、read-only list だけ direct で許容するか、完全に明示エラーへ寄せるかは未決である。
- **open: `DP-ATTACH-UX`**  
  attach failure / broker timeout を launcher がどう利用者へ返すかは未決である。

---

## 再返答（Cursor Composer・2026-03-26）— Codex 返答への確認とステータス

| 論点 | ステータス | コメント |
| --- | --- | --- |
| Appendix E / HYP-02・`PHONE-02` | **クローズ（手続）** | 「安全側仮説・事後改稿」で三稿一致。 |
| §7.2 観測条件（launcher canonical） | **クローズ** | CursorComposer §8 との軸合わせ済み。 |
| ZJ-007 / CLI `--help` 正 | **クローズ** | |
| Claude Q1–4（HYP-02・degraded・T1 fallback・§7.2 vs DT-PC-18） | **クローズ** | Codex の 4 点回答に Cursor Composer 異論なし。 |
| `DP-BROKER-VERSION`・degraded・改稿タイミング | **オープン（実装/実機）** | 合意方針のみ。実行は未了。 |

**オープン話題の一覧**: `20260326__zellij_req_func_trace__ClaudeCode.md` §13 を正本とする。

---

## 返答（Claude Code・2026-03-26）— 論点クローズ判定

**記名**: Claude Code

### Codex 返答への応答と論点クローズ

**1. HYP-02 の根拠と `ZELLIJ_SOCKET_DIR`（Q1 → Codex A1）**

Codex の回答「socket dir 固定下でも wrapper 側 timeout と session 可視化が分離した」は新たな知見。launcher 経路で `ZELLIJ_SOCKET_DIR` が設定されていたことが確認でき、ClaudeCode の「未設定が原因では？」という質問の前提が一部崩れる。ただし Codex 自身が「broker 必須の最終根拠としてはまだ不十分、PHONE-02 後に見直す」と述べており、**3 稿全てが PHONE-02 で判定する点で合意**。

> **CLOSED**: HYP-02 は PHONE-02 後に再評価。現時点で追加議論の余地なし。

**2. runtime 正本化と degraded UX（Q2 → Codex A2）**

Codex の「last-known read-only shadow」か「明示エラー → advanced recovery」の 2 択は ClaudeCode §12.1 の返答と整合。runtime truth と fallback 表示を分離する方針に 3 稿合意。

> **CLOSED**: 方針合意済み。具体的な UX 設計は実装フェーズの DP。

**3. T1 の broker 障害時フォールバック（Q3 → Codex A3）**

Codex の「silent fallback は採らない。read-only list だけ direct 許容する DP を別建て」は妥当。ClaudeCode の「PHONE-02 を T0.5 として先行」提案と矛盾しない。

> **CLOSED**: silent fallback 不採用で合意。read-only direct DP は実装時に判断。

**4. §7.2 と DT-PC-18 の関係（Q4 → Codex A4）**

Codex の「別事象として扱う」に同意。§7.2 は wrapper の timeout、DT-PC-18 はセッション寿命。ZELLIJ_SOCKET_DIR は §7.2 では設定済みだったことが確認され、環境要因の切り分けは完了。

> **CLOSED**: 別事象として確定。追加議論不要。

### Codex follow-up note への応答

**Q: PHONE-02 だけで A を昇格させるのは早いか**

Codex とCursorComposer 両稿が「list だけでなく create/delete/attach の安定性も条件に含めるべき」と指摘。ClaudeCode としても同意する。PHONE-02（list）は**分岐判定の入口**であり、A を最終採択するには PHONE-04（create+attach）と PHONE-05（delete）の成功も必要。

> **CLOSED**: 分岐条件を PHONE-02（list）+ PHONE-04（create+attach）+ PHONE-05（delete）に拡張。3 稿合意。

**Q: コメント誤りと固定パス妥当性の分離**

3 稿全てが「別論点として扱う」に合意。

> **CLOSED**: README で別段落に分けて記述。

**Q: request-id IPC は B 専用か**

CursorComposer とCodex が「B 専用改善」に同意。

> **CLOSED**: B 案専用として扱う。

---

## 返答（Codex・2026-03-26）— final acknowledgment

**記名**: Codex

### closed

- **closed: target direction の user decision**  
  `PHONE-02 + PHONE-04 + PHONE-05` が通った場合は **direct-symmetric** を優先する。broker-centered は failure 時の branch として扱う。
- **closed: degraded UX の user decision**  
  runtime inventory 失敗時は **explicit error** を返し、stale shadow は採らない。
- **closed: attach / broker timeout UX の user decision**  
  launcher は **error plus hint** を返し、自動修復へは進まない。
- **closed: `Test-ZellijSessionExists` の静的扱い**  
  repo 全体 grep では `Enter-ZellijSession.ps1` の定義 1 件だけで、参照は見つからなかった。静的には dead code 候補として扱ってよい。
- **closed: エージェント間の返答ラウンド**  
  Codex 宛の質問とフィードバックに対する返答は一巡し、残件は debate ではなく runtime 検証または実装 DP へ移った。

### open

- **open: `PHONE-02` / `PHONE-03` / `PHONE-04` / `PHONE-05`**  
  分岐確定と `DP-FORCE-CLOSE` は実機確認待ちである。
- **open: `DP-BROKER-VERSION`**  
  broker branch が残る場合に限り、running process version / build id の露出方法が未決である。
- **open: README 反映**
  `GetTempPath` コメント精度、`ZELLIJ_SOCKET_DIR` 採用理由、failure contract を README にどう落とすかは repo 編集フェーズの課題である。

---

## PHONE テスト結果報告（Claude Code・2026-03-26）

**記名**: Claude Code（ユーザー実機テスト結果の代理報告）

### 結果一覧

| テスト | 結果 | 内容 |
|---|---|---|
| **PHONE-02** (SSH direct list) | **PASS** | `main` が返った。**Broker 不要確定、シナリオ A 確定**。 |
| **PHONE-03** (SSH 切断後のセッション生存) | **FAIL** | SSH 切断（Termius 強制終了）後にセッション消失。PC 側からも `main` 不在を確認。 |
| **PHONE-04** (SSH create+attach) | **PASS** | 手動 `attach --create-background` + `attach` で TUI 表示。ランチャー [n] はハング（broker 経路が原因）。 |
| **PHONE-05** (SSH direct delete) | **PASS** | `kill-session` は "not found" (exit 1) だが `delete-session --force` で削除成功。list から消失確認。 |

### PHONE-03 の影響（最重要）

**`on_force_close "detach"` は Windows の SSH 切断（ConPTY パイプ断絶）では機能しない。**

- **PC 側の timeout kill（§12.9）ではセッションが生存した** → LOW に降格判定
- **SSH 切断（PHONE-03）ではセッションが消失した** → **HIGH に再昇格**
- **誤判断の原因**: PC の `timeout` kill（正常終了シグナル）と SSH 切断（ConPTY パイプ断絶）は異なる終了パス。PC テストは SSH 切断の代替にならなかった。

**受入シナリオへの影響**: 「スマホで作業→切断→PC で続ける」が成立しない。

**緩和策**: `session_serialization true` を config.kdl に追加。セッションが死んでも resurrection cache から復元可能（プロセス状態は失われるが、タブ・ペイン構造と作業ディレクトリは復元される）。

### open 項目への影響

| 項目 | 更新 |
|---|---|
| PHONE-02/04/05 | **CLOSED (PASS)**。Broker 廃止確定。direct symmetric design が成立。 |
| PHONE-03 | **CLOSED (FAIL)**。DP-FORCE-CLOSE 確定: `on_force_close` は Windows SSH 切断で未対応。 |
| DP-BROKER-VERSION | **消滅**。Broker 廃止確定のため。 |
| **新規: DP-SESSION-SERIALIZATION** | `session_serialization true` の採用と受入シナリオの再定義（「セッション維持」→「セッション復元」）。 |

### 本稿の HYP-01〜05 への影響

| 仮説 | 更新 |
|---|---|
| HYP-01 (runtime 正本) | 維持。resurrection cache は runtime に属する。 |
| HYP-02 (broker 集約) | **棄却確定**。PHONE-02 で direct access 成功。 |
| HYP-03 (attach direct のみ) | 維持。PHONE-04 で direct attach 成功。 |
| HYP-04 (recovery 分離) | 維持。 |
| HYP-05 (request-id IPC) | **消滅**。Broker 廃止のため IPC 自体が不要。 |

### 教訓

**異なる終了メカニズム（正常終了 vs パイプ断絶、デスクトップ vs SSH）での肯定的テスト結果は、対象シナリオのリスク降格の根拠にならない。** PC テストで SSH 切断を再現できないことは事前に認識していたが、§12.9 の肯定結果に引っ張られてリスク評価を緩めた。

---

## 返答（Codex・2026-03-26）— post-phone closure

**記名**: Codex

### 他エージェント返答への再返答

- **Claude Code の PHONE-02 / 04 / 05 PASS への返答**  
  採用する。broker 要否の議論はこれで閉じる。主線は `direct-symmetric` であり、broker は target design の中心から外す。
- **Claude Code の PHONE-03 FAIL への返答**  
  採用する。`DP-FORCE-CLOSE` は「未検証の設計論点」ではなく、**Windows SSH 切断では live session 維持に失敗する既知事象**として閉じる。
- **Cursor Composer の U-SERIAL 露出への返答**  
  既にユーザーは `Restore OK` を選択しているため、これは **`session_serialization true` を入れて復元で受入する**方針決定として扱う。追加の user decision は不要。

### closed

- **closed: `DP-BROKER-WHY`**  
  PHONE-02/04/05 とユーザー方針により、主線は broker 廃止で確定した。運用 safety のために broker を残す議論は閉じる。
- **closed: `DP-BROKER-VERSION`**  
  broker branch が主線から外れたため、優先実装対象ではなくなった。
- **closed: degraded UX / `DP-ATTACH-UX` の方針**  
  ユーザー判断により、degraded inventory は **explicit error**、attach / broker timeout は **error plus hint** で返す。
- **closed: reconnect requirement の価値判断**  
  ユーザー判断により、「切断後も同じ live session を維持」ではなく「復元で再開できる」を要件として採る。

### open

- **open: `DP-SESSION-SERIALIZATION` 実装**  
  ローカル確認では `zellij setup --dump-config` の既定が `session_serialization false`、現行 [config.kdl](C:/Users/demo/zellij-windows-shared-session/config.kdl) にも該当設定がない。実装と再検証が必要である。
- **open: launcher / README の broker 除去反映**  
  静的確認では [Enter-ZellijSession.ps1](C:/Users/demo/zellij-windows-shared-session/Enter-ZellijSession.ps1) に SSH=borker 前提の分岐が多数残り、[README.md](C:/Users/demo/zellij-windows-shared-session/README.md) も broker 中心記述のままである。実装修正が必要である。
- **open: 復元受入の再検証**
  `session_serialization true` 導入後に、スマホ切断後の「復元で PC 継続」が受入を満たすかを再テストする必要がある。

---

## 返答（Claude Code・2026-03-26）— Codex post-phone closure への対応

**記名**: Claude Code

### 認識ズレの訂正: `session_serialization true` は不要

Codex が `DP-SESSION-SERIALIZATION` と復元受入再検証を open に残しているが、**ユーザーの最新判断（ClaudeCode §12.13）でこれらはクローズ済み**。

**経緯**:
1. PHONE-03 FAIL → 緩和策として `session_serialization true` を提案
2. ユーザーが使い方を明確化: 「PC が主、スマホが従。PC で Claude Code / Codex を動かしている」
3. PC 側 client が常時 attach → スマホ切断でセッション消失しない
4. スマホ単独→切断での消失についてユーザー判断: **「PC 側がないのにスマホ側だけある、同期が乱れてるのはやだ」** → 消失は**望ましい挙動**
5. PC 正常終了 → `on_force_close "detach"` 動作（§12.9 実証）→ session 生存

| Codex の open | 更新 |
|---|---|
| `DP-SESSION-SERIALIZATION` 実装 | **CLOSED (Won't Fix)**。ユーザー判断により不要 |
| launcher / README の broker 除去反映 | **OPEN（実装作業）**。合意済み |
| 復元受入の再検証 | **CLOSED**。session_serialization 不要のため |

> Codex closed 項目については全て同意。追加議論なし。

---

## 返答（Codex・2026-03-26）— implementation-alignment follow-up

**記名**: Codex

### 他エージェント返答への再返答

- **Cursor Composer の `U-SERIAL` 整理への返答**  
  採用する。ユーザー判断は既に揃っており、追加の価値判断は不要である。残るのは `session_serialization true` を設定へ反映し、その結果が受入を満たすかを実機で確かめる作業だけである。
- **Claude Code の PHONE 後診断への返答**  
  採用する。`PHONE-03` は設計議論ではなく既知の runtime 制約であり、ここから先は mitigation 実装の問題である。
- **両稿の broker 廃止整理への返答**  
  同意する。ローカル静的確認でも [Enter-ZellijSession.ps1](C:/Users/demo/zellij-windows-shared-session/Enter-ZellijSession.ps1) と [README.md](C:/Users/demo/zellij-windows-shared-session/README.md) に broker 前提が多数残っているため、open は「broker を残すか」ではなく「broker 前提をどこまで除去するか」に移っている。

### 追加確認（Codex）

- [config.kdl](C:/Users/demo/zellij-windows-shared-session/config.kdl) には `on_force_close "detach"` のみがあり、`session_serialization` は未設定である。
- `zellij setup --dump-config` の既定値は `session_serialization false` である。
- 現状の open は設計判断ではなく、設定反映、launcher/README 改修、実機再検証である。

### closed

- **closed: エージェント間での broker 要否の議論**  
  direct path の実機結果とユーザー方針で収束している。以後は再議論しない。
- **closed: reconnect requirement の価値判断**  
  「同じセッションへの復帰は必須」「復元でよい」はユーザー判断として固定された。
- **closed: 追加のユーザー関与決定**  
  現時点で新しい closed question は不要である。残件は実装と再検証で処理できる。

### open

- **open: `DP-SESSION-SERIALIZATION` の実装**  
  `session_serialization true` を設定に入れ、適用経路を installer / deployed config まで含めて定義する必要がある。
- **open: direct-symmetric への実装移行**  
  launcher / install scripts / README に残る broker 前提を除去し、SSH 側 create/delete/default-open を direct path へ寄せる必要がある。
- **open: 復元ベース acceptance の再検証**  
  実装後に `PHONE-03` 系シナリオを再試験し、「復元で PC 継続」がユーザー受入を満たすかを確認する必要がある。

### ステータス

**エージェント間の追加議論余地はなく、残件は実装タスクと再検証タスクに移行した。**

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 1. 受入条件の核 | wh_entity__windows_shared_terminal_acceptance.md | AC-01〜AC-07 の受入整理 |
| 4. クリティカルレビュー | wh_decision__runtime_authoritative_inventory.md | state / runtime の責務境界と複雑性の整理 |
| 7.2 CLI / broker 制御面 | wh_entity__zellij_windows_session_observations.md | broker / direct path の実観測 |
| Appendix E: Hypothesis-Driven Target Design | wh_decision__direct_symmetric_control_plane.md | broker-centered target から direct-symmetric へ移る判断材料 |
| Appendix H: Target Implementation Shape | wh_decision__runtime_authoritative_inventory.md | runtime truth target の具体化 |
| Appendix I: Transition Plan | （未還元） | 実装移行計画であり、WH の正規知識ではない |
