# WindowsネイティブでiPhoneから“ターミナル同期”するための設計・実装ガイド

iturn9image7turn8image2turn9image1turn9image4

## エグゼクティブサマリ

Windowsローカル（WSLなし）でiPhone（Termius等）から「同じターミナル作業状態に復帰・共有」するには、**リモート接続（SSH）**と**セッション多重化（ターミナルマルチプレクサ）**を分離して設計するのが最短です。Windows標準のOpenSSH Serverはサービスとして常駐でき、設定もMicrosoft公式手順が揃っています。citeturn24view0turn21search2

推奨構成は次のとおりです（“制約なし”前提で最大公約数の実用性を狙い、必要に応じて段階導入）：

- **接続レイヤ**：Windows標準 **OpenSSH Server（sshd）** を常駐サービス化し、**PowerShellを既定シェル**として提供（cmd既定を変更）citeturn21search2turn11view1  
- **同期レイヤ**：Windowsネイティブ対応が入った **Zellij（ターミナルマルチプレクサ）** を採用し、「セッションを作る/切り替える/再接続する」をZellij側で担保（セッション管理UI・セッション復元・複数クライアント対応）citeturn14view0turn18view0turn13search0turn25search20  
- **ネットワーク**：  
  - LAN内なら直SSH（最小構成）  
  - 外から入るなら **ZeroTier** を第一候補（ポート開放を避けやすく“仮想NICとして同一LAN風”を作れる）citeturn29view0  
  - 一時用途なら **ngrok TCP** でSSHを公開（短期・検証向け。運用は要設計）citeturn26search1  
- **iPhoneクライアント**：Termiusで**SSH鍵認証**を基本にし、必要ならJump Host（踏み台）チェーンやポートフォワーディングもTermius側で構成可能citeturn21search0turn21search1turn29view1

結論の確信度：**78%**。  
根拠（強）：OpenSSH/PowerShell/Termiusは公式ドキュメントが整備され、Windowsでのsshdの動作（ConPTY利用）も公開情報がある。citeturn24view0turn12view0turn21search0  
不確実性（中）：ZellijのWindowsネイティブ対応は比較的新しく（0.44.0でWindowsサポートが強調）、環境差分のトラブル可能性があるため、**代替（tmux on MSYS2/Cygwin、RDP等）を併記**してリスクを下げる。citeturn25search20turn27search1turn27search0

---

## 要件と検討軸

本件の“ターミナルレベルでの同期”を、要件として分解すると次の4層になります。

**同期の意味（ターミナル同期の定義）**  
- 接続が切れても作業プロセスが続き、**再接続で同じ作業場（セッション）に戻れる**（attach/detach）。  
- PC側のローカルウィンドウ（Windows Terminal等）とiPhone側が、**同一セッションに同時接続できる**（観察だけ/操作も、を設計で選べる）。  
- 複数プロジェクト用に、**複数セッションを並行管理**できる（一覧・切替・削除・復旧）。

**検討軸（質問で指定された項目に対応）**  
- セッション共有方式：tmux互換（tmux/Zellij）、Windows代替（ConEmu/Windows Terminalの復元）、接続方式（SSH/PowerShell Remoting）、TTY基盤（ConPTY/WinPTY）  
- 永続化と“ローカルにウィンドウが残る”UX：孤児化回避、切断時の挙動、明示detachの要否、復元（resurrect）の可否  
- 複数同時セッションと接続フロー：PC起点/スマホ起点の双方で「作成→共有→再接続」  
- 認証・ネットワーク：LAN、NAT/ポートフォワード、リバースSSH、ZeroTier、ngrok 等  
- iPhoneクライアント互換：Termius（SSH鍵、Jump Host、PF）  
- 実装性：コマンド・設定ファイル・サービス化・起動順・復旧/ログ

---

## 比較表と案別評価

下表は「iPhone（Termius=SSHクライアント）から入ってターミナル同期する」観点での比較です（◎=強い / ○=可 / △=条件付き / ✕=不適）。

| 案 | セッション同期（attach/detach） | 同時接続（PC+iPhone） | Termius互換 | セキュリティ設計のやりやすさ | 実装難度 | コメント（要点） |
|---|---|---:|---|---|---|---|
| OpenSSH + **Zellij（推奨）** | ◎（セッション管理/復元/共有）citeturn14view0turn18view0turn13search0 | ◎（マルチプレイヤ/カーソル設計あり）citeturn23view0turn13search0 | ◎（SSHで入ってZellijを起動）citeturn21search0 | ○（鍵認証/ユーザ制限/ZeroTier併用容易）citeturn11view0turn29view0 | ○ | Windowsネイティブ対応が新しめなので、まずはLAN内で安定性確認→外部公開へ段階的に。citeturn25search20 |
| OpenSSH + **tmux（MSYS2/Cygwin）** | ◎（server-client、セッション保持）citeturn27search1turn7search10 | ◎（複数クライアントattachの概念あり）citeturn7search18 | ◎ | ○ | △ | tmuxは強いが、Windows純正ではなくMSYS2/Cygwin層が増える。WinPTY等の相性も意識。citeturn27search2turn27search0turn27search1 |
| OpenSSHのみ + PowerShell（多重化なし） | ✕（切断＝基本終了） | ✕ | ◎ | ○ | ◎ | “同期”要件に届かない。ConPTYはPTY提供であって同期機能ではない。citeturn12view0 |
| **PowerShell Remoting（切断セッション）** + SSH/WSMan | ○（切断セッション自体は可能）citeturn10search1turn10search0 | △ | ✕（TermiusはWSMan/PSRP非対応前提） | ○ | △ | PSSessionは切断/再接続できるが、**Enter-PSSessionの対話セッションは再接続不可**など制約があり、iPhone汎用SSHクライアント前提では不利。citeturn10search0turn1search3 |
| **RDP（Windows App/Microsoft RD）**でPC画面に入る | ○（RDPセッション継続） | △（同時利用が“画面共有”になりがち） | ○（Termius不要） | △（RDP公開は要注意） | ○ | “ターミナル同期”というより“GUIセッション継続”。重いがトラブル時の最終手段としては強い。 |
| **Zellij Web Client**（ブラウザ） | ○（セッション共有/認証トークン）citeturn25search0turn25search13 | ◎（read-onlyトークン等）citeturn25search13turn25search20 | △（TermiusではなくSafari等） | △（公開範囲/TLS/トークン運用が要） | △ | Termius必須でなければ強力な代替。モバイルはブラウザで完結。citeturn25search0 |
| **tmate/teleconsole** 等の外部中継型 | ◎（共有に特化）citeturn15search1turn15search13 | ◎ | △（仕組み次第） | ✕〜△（第三者サービス依存） | △ | Windowsネイティブ縛りでは採りにくい。短期の“見せる/支援受ける”用途向け。citeturn15search1turn15search13 |

---

## 推奨構成の設計

推奨は **「OpenSSH（接続） + Zellij（同期）」** を基本骨格にし、ネットワークは「LAN→ZeroTier→（必要なら）ngrok」の順で段階導入します。

**ポイント：ConPTY/WinPTYの位置づけ**  
Windows OpenSSHは、Windows 10+ / Server 2019+ では **ConPTY（pseudo console）** をsshd側で利用してTTY/PTYを実現します。つまり、SSHで“対話的に動く”土台はConPTYが担保しますが、**セッション同期（永続・共有）そのものは別レイヤ（Zellij/tmux）が必要**です。citeturn12view0turn4search0  
一方、MSYS2/Cygwin系ではWindowsコンソールとの橋渡しとしてWinPTYが使われる文脈があり、tmux導入時はこの層の相性も検討対象になります。citeturn27search2turn27search1

**Zellijを推す理由（Windowsネイティブ縛り + iPhone）**  
- セッション一覧（list-sessions）、kill、attachといった管理コマンドが公式に整理されているciteturn14view0  
- セッション復元（resurrection）が標準で、クラッシュ/終了後にも“作業場”を戻しやすい（実行中プロセスの完全復元ではなく「レイアウト/コマンド等の復元」）citeturn18view0  
- 複数クライアントで同一セッションに入りやすく、接続設計として「操作可」「read-only（見るだけ）」を作れる（watchやread-only tokenなど）citeturn25search20turn25search13  
- Zellijの設定例には、**強制終了時の扱い（detach/quit）**、**簡易UI（フォント依存低減）**、**マルチユーザ時のミラー/個別カーソル**の選択肢が明記されており、モバイル運用に寄せやすいciteturn23view0  
- 0.44.0のニュースでWindowsサポートが明示されている（＝WSLなしの方向性が強い）citeturn25search20

**セキュリティ最小権限の基本方針（推奨）**  
- SSH用に**専用ローカルユーザ**を作り、Administratorsに入れない（管理者だと `administrators_authorized_keys` 等Windows特有の扱いが増えて事故りやすい）citeturn11view0turn28search1  
- 認証は**公開鍵**を基本にし、ブルートフォース面（パスワード）を閉じる（sshd_configで無効化）citeturn11view0  
- 接続経路は、可能なら**ZeroTier等で“閉域化”**してからSSH（ルータの22番開放を避ける）citeturn29view0  
- 監査/調査のため、ログはEvent Viewer（既定）＋必要に応じてファイルログをオンにするciteturn26search3turn26search15

---

## 実装手順

以下は「Windows 11（同等のWindows 10/Serverでも概ね同様）」を想定した、実用優先の手順です。コマンドは原則PowerShell（管理者）で実行します。

### 接続フロー（全体像）

```mermaid
flowchart LR
  subgraph iPhone
    T[Termius]
    ZT_i[ZeroTier(Optional)]
  end

  subgraph WindowsPC["Windows PC (ローカル)"]
    sshd[OpenSSH Server (sshd)\nService]
    PS[PowerShell (DefaultShell)]
    ZJ[Zellij session(s)\nattach/detach]
    ZT_w[ZeroTier(Optional)]
  end

  T -->|SSH| sshd --> PS --> ZJ
  ZT_i -. "仮想LAN" .- ZT_w
  T -. "SSH over ZeroTier IP" .-> sshd
```

### Windows側：OpenSSH Serverの導入と起動

1) **OpenSSH Serverをインストール（Windows標準機能）**  
Microsoftの手順では、Optional Featuresから追加するか、PowerShellで `Add-WindowsCapability` を使います。citeturn24view0

```powershell
# OpenSSH が利用可能か確認
Get-WindowsCapability -Online | Where-Object Name -like 'OpenSSH*'

# OpenSSH Server を導入
Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
```

2) **sshdサービスを起動・自動起動化**（推奨）citeturn24view0turn11view0

```powershell
Start-Service sshd
Set-Service -Name sshd -StartupType Automatic
Get-Service sshd
```

3) **ファイアウォール確認**  
インストール時に `OpenSSH-Server-In-TCP`（22/TCP）ルールが作られ、開いていないと接続拒否になります。citeturn24view0  
（LAN内限定なら、後で“特定プロファイル/特定インターフェース”に絞るのが安全）

### Windows側：PowerShellをSSHの既定シェルにする

Windows OpenSSH Serverの既定はcmd.exeなので、PowerShellを使いたい場合は **レジストリ `HKLM:\SOFTWARE\OpenSSH` の `DefaultShell`** を設定します。citeturn11view1turn21search2

```powershell
New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" `
  -Name "DefaultShell" `
  -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
  -PropertyType String -Force
```

（PowerShell 7 を使いたい場合は `pwsh.exe` のフルパスに置き換えます。）

### Windows側：最小権限ユーザと鍵認証の設定

1) **専用ユーザ（例：`sshterm`）を作成**  
ここは組織ポリシーに合わせてください。ポイントは「管理者にしない」。管理者グループだとWindows OpenSSHの既定設定で `administrators_authorized_keys` を参照する挙動が絡みやすく、運用が複雑化します。citeturn28search1turn11view0

2) **OpenSSH Usersグループで利用者を絞る（任意だが推奨）**  
Microsoft手順でも「必要ならOpenSSH Usersグループに追加」と示されています。citeturn24view0

3) **鍵ペア作成（クライアント側）**  
Windows OpenSSHのキー管理ドキュメントでは、キーの重要性（秘密鍵が漏れるとそのユーザとしてログイン可能）や、`ssh-keygen` で鍵を作る流れが説明されています。citeturn11view0

（例：PCで作る場合）

```powershell
ssh-keygen -t ed25519
# 生成された .pub をサーバ側 authorized_keys へ
```

4) **`authorized_keys` の配置と権限**  
- Windows OpenSSHでは権限不備があると壊れやすい（“Improper file permissions will likely result in a broken configuration”）ため、Win32-OpenSSH側が提供する **権限修復スクリプト**の利用が案として現実的です。citeturn28search2turn28search9  
- 管理者ユーザでは `C:\ProgramData\ssh\administrators_authorized_keys` を使う既定挙動があるため、今回は避ける（＝非管理者ユーザを推奨）。citeturn28search1

### 同期レイヤ：Zellijの導入と基本動作

1) **ZellijをWindowsに導入**  
公式サイトはWindowsダウンロードと、PowerShellでの簡易導入コマンドを提示しています（スクリプト実行なので、組織環境では内容確認の上で実施が無難）。citeturn25search10

```powershell
# 公式が案内している“試す”導入（要レビュー）
irm https://zellij.dev/launch.ps1 | iex
```

2) **Zellijで“セッションを一覧・attachする”**  
Zellijの公式コマンド一覧では、`list-sessions` と `attach` が明示されています。citeturn14view0

```powershell
zellij list-sessions
zellij attach <session-name>
```

3) **モバイル運用向けの最小設定（例）**  
Zellijの設定例には、  
- ターミナルが閉じられたときの挙動（既定はdetach）  
- 簡易UI（フォント依存を下げる）  
- マルチユーザ時に“ミラー（同画面共有）”か“各自カーソル”か  
が記載されています。citeturn23view0

Zellij側の設定ファイル探索は `--config-dir` / `ZELLIJ_CONFIG_DIR` / `config.kdl` といった仕組みが公式に説明されています（Windowsパス差異を吸収したい場合に有用）。citeturn22search1

例（概念例：`config.kdl` の一部として置く想定）：

```kdl
// モバイルで文字化け/表示崩れを減らしたい場合
simplified_ui true

// マルチユーザで同じ画面を“完全に同期表示”したいなら true
// それぞれ別カーソル（干渉軽減）なら false（例示は false が既定と読み取れる）
mirror_session false

// セッション終了/クラッシュ後の復元を強化したい場合（Zellijはセッション直列化/復元の説明あり）
session_serialization true
pane_viewport_serialization true
scrollback_lines_to_serialize 2000
```

セッション復元（resurrection）は、セッションのレイアウトやペインのコマンド等を直列化してキャッシュに保持し、`list-sessions` やセッションマネージャから復元できる、と説明されています。citeturn18view0

### iPhone側：Termiusでの接続設定例

1) **SSH鍵で接続（Termius公式手順）**  
Termius公式は「Hostを作り、IP/Port/Usernameを入れ、Keyを追加して秘密鍵をimport/pasteし、Connect」と案内しています。citeturn21search0

2) **ネットワーク別のHost作り分け**  
- LAN用：`192.168.x.y:22`（または任意ポート）  
- ZeroTier用：ZeroTierで付与された仮想IP（例：`10.x.y.z:22`）  
- ngrok用：ngrokのTCPエンドポイント（`host:port`）

3) **Jump Host（踏み台）チェーン（必要な場合）**  
Termiusは複数Jump Hostを鎖状につなぐ「Host Chain」を案内しています。citeturn21search1  
（例：外部からは踏み台だけ公開し、内部は踏み台→WindowsへSSH、など）

4) **Termiusのポートフォワーディング（必要な場合）**  
Termiusにはポートフォワーディングのウィザードがあり、classic formへの切替も可能とされています。citeturn29view1turn26search2  
（本件のメインは“ターミナル同期”なので必須ではありませんが、「社内LANのHTTP管理UIをiPhone Safariで見る」等で活きます。）

### リモート（外出先）からの到達性を作る

**ZeroTier（推奨：閉域化寄り）**  
ZeroTierは「VPNクライアントのような仮想ネットワークポート」を提供し、各ネットワークが仮想tapポートとして振る舞う、と説明されています。Windowsの作業ディレクトリも明記されています。citeturn29view0  
運用の基本は「WindowsとiPhoneを同一ZeroTierネットワークに参加させ、TermiusはZeroTier IPへSSH」です。

**ngrok（次点：短期・検証向け）**  
ngrok公式は「SSHサーバ（22番）へTCPエンドポイントを張って公開し、リモートから接続できる」と説明しています。citeturn26search1  
これは“便利さ”と引き換えに「第三者中継」「公開URL/ポートの運用」「アカウント/課金/監査」を設計に含める必要があるため、恒常運用より“短期”が向きます。

---

## 運用・障害対応

### セッション一覧・復旧

- **稼働中セッション一覧**：`zellij list-sessions`（公式コマンド）citeturn14view0  
- **セッション復元**：Zellijは“既定でセッションを直列化してキャッシュに保存し、intentional quit / crash後に再作成できる”と説明しています。citeturn18view0  
- **同時接続で“操作させたくない”場合**：Zellijのread-only共有（watchやread-only token）に関するリリース記述があります。citeturn25search20turn25search13

### SSHログ・トラブルシュート

- **既定ログ**：OpenSSH Serverは既定でWindows Event Viewerへログ送信、とMicrosoftが明記しています。citeturn26search3  
- **ファイルログ**：詳細ログをファイルに出す場合、`sshd_config` の `SyslogFacility` 等を設定し、`%ProgramData%\ssh\logs` 配下に出力される旨がMicrosoftに記載されています。citeturn26search3turn26search15  
- **権限起因の故障**：Win32-OpenSSHは「権限不備は壊れた設定につながる」ため、権限チェック/修正スクリプト（FixHostFilePermissions / FixUserFilePermissions）を案内しています。citeturn28search2turn28search9  

### “ローカルにウィンドウが残る”UXの作り方（孤児化回避）

考え方は「PCローカルのWindows Terminalは“ビューア/クライアント”で、Zellijセッションが“本体”」です。  
- PC側：Windows TerminalでZellijセッションに入って作業  
- iPhone側：Termiusで同一Zellijセッションへ入る  
- 切断時：Zellij側のdetach/復元設計で“本体”を残す（強制終了時の扱いも含めてZellij設定で寄せられる）citeturn23view0turn18view0  

---

## 代替案と拡張

**tmux（MSYS2/Cygwin）へ寄せる**  
ZellijのWindows安定性に不安がある場合、tmuxは長期の実績とserver-clientモデルが明確です。Cygwinのパッケージサマリでも「server-client systemで、必要時にサーバが作成されセッションを保持する」と説明されています。citeturn27search1turn7search10  
ただしMSYS2/Cygwin層が増え、WinPTYなど“Windowsコンソールとの橋渡し”要素も絡むため、Windowsネイティブ最短路ではありません。citeturn27search2turn27search0

**Zellij Web Client（Termius不要）**  
iPhone側を“ブラウザ（Safari）”に寄せるなら、Zellijにはブラウザで動かすWeb Clientがあり、内蔵Webサーバ（既定off）と認証/セッション管理が説明されています。citeturn25search0turn25search6  
read-onlyトークン発行（`zellij web --create-read-only-token`）もリリース情報として示されています。citeturn25search13turn25search20  
ただし公開範囲/TLS/トークンの扱いは運用設計が必要で、Termius SSH一本より“設計点”が増えます。

**RDP（GUI継続の最終手段）**  
「とにかく外からWindowsの作業状態へ戻る」が目的ならRDPでも実務は回りますが、ターミナル同期というより“GUIセッション継続”で、公開面のセキュリティ設計も変わります（ここは組織標準に合わせる領域）。

**tmate/teleconsole（短期共有・支援受け用途）**  
外部中継で“その場で共有”に強い一方、Windowsネイティブ縛りでは採用しづらく、第三者サービス依存も増えます。citeturn15search1turn15search13

---

### 推奨構成まとめ（必要ソフト一覧）

- Windows標準：OpenSSH Server（sshd）、PowerShell（既定シェル化）citeturn24view0turn11view1  
- セッション同期：Zellij（Windowsサポートのリリース系統）citeturn25search20turn14view0  
- iPhone：Termius（SSH鍵接続、必要ならJump Host/Port Forwarding）citeturn21search0turn21search1turn29view1  
- リモート到達（推奨）：ZeroTier（Windows/iPhoneを同一仮想LANへ）citeturn29view0  
- 一時運用（次点）：ngrok TCPでSSH公開citeturn26search1  

最小権限の要点：  
- SSH専用の非管理者ユーザ（管理者挙動の複雑化を避ける）citeturn28search1turn11view0  
- 鍵認証中心（ssh-keygenと鍵管理の原則）citeturn11view0  
- 監査ログはEvent Viewer＋必要に応じてファイルログciteturn26search3turn26search15