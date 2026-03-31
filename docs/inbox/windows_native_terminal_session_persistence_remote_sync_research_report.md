# Windows ネイティブ環境におけるターミナルセッション永続化・リモート同期ソリューション調査レポート

## 1. 結論と実現可能性

ご要望の「Windows ネイティブ環境（WSL不使用）で、iPhoneとローカルPC間でターミナルセッションを双方向に共有・同期する」という要件について、広範囲なリサーチを行った結果、**「条件付きで可能」** という結論に至りました。

最も推奨されるソリューションは、Windows ネイティブのターミナルマルチプレクサである **`psmux`** と、Windows 標準の **`OpenSSH Server`**、そしてセキュアな接続を提供する **`Tailscale`** を組み合わせた構成です [1] [2] [3]。

「条件付き」とした理由は、**「リモートで立てたセッションがローカルの独立したウィンドウとして自動的に現れる」という挙動の実現が困難**であるためです。ターミナルマルチプレクサは「バックグラウンドのサーバープロセス（セッション）」と「フロントエンドのクライアント（ウィンドウ）」を分離するアーキテクチャを採用しているため、リモートで作成したセッションをローカルで見るには、ローカルのターミナルからそのセッションに「アタッチ（接続）」する操作が必要になります。この制約を許容できれば、体験の同質性やセッションの永続化といった中核的な要件は完全に満たすことができます。

## 2. 推奨ソリューションの構成要素

本構成は、以下の4つの主要コンポーネントから成り立ちます。

| コンポーネント | 役割 | 採用理由 |
| :--- | :--- | :--- |
| **psmux** | ターミナルマルチプレクサ | Rustで開発されたWindowsネイティブの `tmux` 互換ツールです。WSLやCygwinを必要とせず、PowerShellとの親和性が極めて高く、セッションの永続化と共有を実現します [1]。 |
| **OpenSSH for Windows** | SSHサーバー | Windows 10/11 に標準搭載されているSSHサーバーです。デフォルトシェルをPowerShellに設定することで、SSH接続直後からネイティブな環境を利用できます [4]。 |
| **Tailscale** | オーバーレイネットワーク | PCとiPhoneを安全なプライベートネットワークで結びます。ルーターのポート開放などの複雑な設定なしに、どこからでもPCにSSH接続できるようにします [5]。 |
| **Termius** | SSHクライアント | iPhone上で動作するモダンなSSHクライアントです。Tailscale経由でPCのOpenSSHに接続し、`psmux` セッションを操作します [6]。 |

## 3. ワークフロー（実際のユースケース）

ご提示いただいたストーリーは、この構成によって以下のように実現されます。

1. **ローカルPCで作業開始**
   Windows Terminal を立ち上げ、`psmux new-session -s work` と入力して「work」という名前のセッションを開始します。ここで通常のPowerShell作業を行います。
2. **退勤・移動**
   ターミナルウィンドウをそのまま閉じるか、デタッチ（`Ctrl+b` の後に `d`）します。`psmux` のバックグラウンドプロセスがセッションを保持し続けるため、作業状態（孤児にならず）はPC上に完全に残ります。
3. **スマホ（iPhone）で作業継続**
   iPhone で Tailscale をオンにし、Termius を開いて自宅/オフィスのPCにSSH接続します。接続後、`psmux attach -t work` と入力すると、先ほどPCで開いていた画面がそのままiPhone上に復元され、作業を継続できます。
4. **スマホから新しいセッションを準備**
   iPhone から SSH接続し、`psmux new-session -s dev` で新しいセッションを立ち上げて環境を準備します。作業後、Termius を閉じます。
5. **翌日、PCでセッションを拾う**
   PCの Windows Terminal を開き、`psmux attach -t dev` と入力します。iPhoneで準備したセッションがローカルのウィンドウ内に表示され、コンテキストを引き継いで作業を再開できます。

## 4. セットアップの概要

この環境を構築するための大まかな手順は以下の通りです。

1. **Tailscale の導入**
   PCとiPhoneの両方に Tailscale をインストールし、同じアカウントでログインして仮想ネットワークを構築します。
2. **OpenSSH Server の有効化と設定**
   Windows の「オプション機能」から OpenSSH サーバーをインストールします。その後、レジストリ（`HKLM\SOFTWARE\OpenSSH\DefaultShell`）を編集し、デフォルトシェルを PowerShell 7 (`pwsh.exe`) に設定します [4]。
3. **psmux のインストール**
   PCの PowerShell で `winget install psmux` を実行し、`psmux` をインストールします [1]。
4. **Termius の設定**
   iPhone の Termius で新しいホストを作成し、接続先に PC の Tailscale IPアドレスを指定します。

## 5. ウィンドウの挙動に関する制約と代替案

前述の通り、「スマホから立ててもローカルのどこかにターミナルウィンドウが出る」という要件については、OSのウィンドウ管理とターミナルマルチプレクサのセッション管理の概念が異なるため、自動化は困難です。セッションは確実にローカルPC上に存在していますが、それを「見る」ためには Windows Terminal 等からアタッチする必要があります。

### 代替案の検討：Zellij 0.44.0
ごく最近（2026年3月23日）リリースされたターミナルマルチプレクサ **Zellij 0.44.0** において、Windows ネイティブサポートと「HTTPS経由でのリモートアタッチ」機能が追加されました [7]。
これにより、SSHを使用せずに `zellij attach https://example.com/my-session` のように接続したり、ブラウザからセッションを共有したりすることが可能になりました。しかし、Windows対応が追加されたばかりであり、PowerShellとの完全な統合や安定性の面で `psmux` に劣る可能性が高いため、現時点では `psmux` を第一候補とすることを推奨します。

## 6. まとめ

WSLを使用せず、WindowsネイティブのPowerShell環境でClaude Codeのような作業をシームレスに引き継ぐには、**`psmux` + `OpenSSH` + `Tailscale`** の組み合わせが現在最も実用的で強力なソリューションです。ウィンドウの自動ポップアップという点にのみ妥協が必要ですが、それ以外の「体験の同質性」「セッションの永続化」「双方向からのアクセス」というコア要件は美しく満たすことができます。

---

### 参考文献
[1] psmux GitHub Repository. "Tmux on Windows Powershell". https://github.com/psmux/psmux
[2] Reddit r/PowerShell. "PSMUX: Native tmux for PowerShell". https://www.reddit.com/r/PowerShell/comments/1r1b26l/psmux_native_tmux_for_powershell_split_panes/
[3] Pete Sena. "How to Run Claude Code From Your iPhone Using Tailscale, Termius, and tmux". Medium. https://petesena.medium.com/how-to-run-claude-code-from-your-iphone-using-tailscale-termius-and-tmux-2e16d0e5f68b
[4] Microsoft Learn. "OpenSSH Server Configuration for Windows". https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh-server-configuration
[5] Tailscale Documentation. "Tailscale SSH". https://tailscale.com/docs/features/tailscale-ssh
[6] Termius. "Modern SSH Client". https://termius.com/
[7] Zellij News. "Zellij 0.44.0: Remote Sessions, Windows Support, CLI Automation". https://zellij.dev/news/remote-sessions-windows-cli/
