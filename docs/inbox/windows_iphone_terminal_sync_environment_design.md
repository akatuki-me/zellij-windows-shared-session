# **Windows環境におけるネイティブターミナルセッションの完全同期とマルチデバイス間ハンドオフのアーキテクチャ設計**

## **序論：ターミナル・ワークスペースのパラダイムシフト**

現代のソフトウェア開発およびシステム運用において、開発環境の連続性（コンティニュイティ）は最も重要な要件の一つとなっている。従来、ターミナルセッションの永続化やリモートからの復帰機能は、UNIX系OSにおける独壇場であり、Windows環境においてはWindows Subsystem for Linux (WSL) や Cygwin、MSYS2といった変換レイヤーを介在させるアプローチが一般的であった1。しかし、このような仮想化レイヤーの導入は、ネイティブなPowerShell環境へのアクセスを複雑化させ、リソースのオーバーヘッドを生む原因となっていた4。

本報告書では、WSLを一切使用せず、純粋なWindowsネイティブのPowerShell環境において、ローカルのWindows PCとリモートのiOSデバイス（iPhone上のTermius等のクライアント）間でターミナルセッションをシームレスに同期・引き継ぐためのアーキテクチャを設計・検証する。特に、「スマートフォンからセッションを立ち上げても、ローカルPCの物理ディスプレイ上にターミナルウィンドウが必ず実体として存在する（孤児プロセス化しない）」という高度な要件と、「Claude Code」のRemote Control機能に見られるような、非同期かつシームレスなマルチデバイス同期体験をいかにして実現するかに焦点を当てる6。

このアーキテクチャの実現は、単なるリモートアクセスの利便性向上にとどまらず、コンピューティングリソースをローカルの強力なPCに集約しつつ、モバイルデバイスを軽量な「操作・監視用ビューポート」として活用する次世代の分散型ワークフローを確立するものである。

## **Windowsコンソールアーキテクチャの進化とConPTYの役割**

ネイティブなWindows環境で高度なターミナル同期を実現するための技術的基盤は、Windowsコンソールアーキテクチャの根本的な刷新によってもたらされた。

## **レガシーコンソールからPseudo Consoleへの移行**

歴史的に、WindowsのコマンドプロンプトやPowerShellは conhost.exe というコンソールホストと密結合していた。UNIXにおける疑似端末（PTY）の概念が存在しなかったため、サードパーティ製のアプリケーションがコンソールの入出力をインターセプトしたり、複数のクライアントに分配（マルチプレクシング）したりすることは極めて困難であった9。この制約により、tmux や screen のようなツールは、Windows上でネイティブに動作することができなかったのである。

しかし、MicrosoftはWindows 10のアップデートにおいて、Windows Pseudo Console (ConPTY) と呼ばれる新しいインターフェースを導入した9。ConPTYは、UNIXのPTYモデルをWindows上に実装したものであり、コマンドラインアプリケーション（PowerShellなど）とターミナルエミュレータ（Windows TerminalやTermiusなど）の間に仮想的な抽象化レイヤーを提供する。これにより、Windowsネイティブのプロセスが入出力を標準的なVirtual Terminal (VT) シーケンスとして送受信できるようになり、POSIX互換のターミナルマルチプレクサをWindows上で直接構築することが可能となった10。

## **ネイティブ・ターミナルマルチプレクサの評価と選定**

ConPTYの導入を受け、Rustなどのシステムプログラミング言語を用いたネイティブWindows対応のターミナルマルチプレクサが登場している。本要件に合致する主要な2つのエンジンを評価する。

## **psmux: PowerShellネイティブなtmuxのドロップインリプレイスメント**

psmux は、WSLやCygwinを一切必要とせず、WindowsのConPTYを直接叩くことで動作するRust製のターミナルマルチプレクサである2。このツールは、UNIXの tmux と完全な互換性を持つように設計されている。

* **コマンドおよびキーバインドの互換性:** Ctrl+b %（ペインの垂直分割）や Ctrl+b d（セッションのデタッチ）など、従来の tmux のマッスルメモリーをそのままWindowsネイティブ環境で活用できる4。さらに .tmux.conf の読み込みにも対応している2。  
* **エイリアス機能:** psmux はインストール時に tmux および pmux というエイリアスを提供するため、ユーザーは意識することなく通常の tmux コマンドとしてPowerShell上で呼び出すことができる1。  
* **セッションの永続化:** セッションをデタッチしてもバックグラウンドでプロセスは維持され、再起動を挟まない限り、いつでも psmux attach コマンドによって以前の作業状態を完全に復元できる1。

## **Zellij (v0.44.0): モダンなマルチプレイヤーワークスペース**

Zellij は、従来のターミナルマルチプレクサの概念を拡張した「ターミナルワークスペース」であり、バージョン0.44.0のリリースによって、Windowsネイティブでの動作を公式にサポートした14。

* **マルチプレイヤー機能:** Zellijの最大の特徴は、複数のクライアントが同一セッションに同時にアタッチできる「コラボレーション機能」である17。ローカルPCとリモートのiPhoneが同時に接続した場合、Googleドキュメントのようにそれぞれ独立した異なる色のカーソルが表示される17。これにより、「どちらからも操作可能で、互いのコンテキストが視覚的に共有される」という要求を高いレベルで満たすことができる。  
* **Terminal-to-Terminal HTTPSリモートアタッチ:** v0.44.0では、SSHを介さずに、内蔵されたWebサーバーを通じてHTTPS経由でリモートセッションに直接アタッチする機能が追加された（例: zellij attach https://example.com/session）16。これは後述するClaude Codeのアプローチに極めて近い。  
* **KDLレイアウトと自動化:** JSONに似たKDLという言語を用いて、ペインやタブの配置を事前に定義し、コマンド一つで複雑な開発環境を一瞬で展開できる19。

## **マルチプレクサの比較と採用の方向性**

以下の表は、Windowsネイティブでの運用を前提とした両エンジンの比較である。

| 機能・特性 | psmux | Zellij (v0.44.0以降) |
| :---- | :---- | :---- |
| **基盤アーキテクチャ** | Rust, ConPTY | Rust, ConPTY |
| **WSL依存** | なし 12 | なし 16 |
| **操作パラダイム** | tmux互換（キーバインド・コマンド） 13 | 独自のモダンUI、フローティングペイン 16 |
| **マルチデバイス同時同期** | ビューポート完全ミラーリング | マルチプレイヤー（独立カーソル対応） 17 |
| **設定管理** | .tmux.conf 2 | KDLレイアウトファイル 19 |
| **リモート接続の拡張性** | SSH経由のPTYフォワーディング | SSH、およびHTTPS直接アタッチ 16 |

「操作を意識せずに普通にターミナルを立ち上げる」というユーザー体験の同質性を重視する場合、既存のターミナルの挙動を透過的に模倣する psmux が適している2。一方、高度なUIとマルチデバイス間での「同時閲覧」における視認性を求めるならば、Zellij が強力な選択肢となる。本アーキテクチャでは、いずれのエンジンを用いても以下のプロトコルと統合可能である。

## **Windows Session 0/1 分離と「孤児化防止」のメカニズム**

本システムの設計において最大の技術的障壁となるのが、「スマホからセッションを立てても、ローカルのどこかにターミナルウィンドウが出る」「孤児や見失ったりしない」という要件である。

通常、iPhone上のTermius等のSSHクライアントからWindows 11に組み込まれているOpenSSH Serverに接続すると、そのセッションはバックグラウンドの非対話型セッション（Session 0、あるいは分離されたリモートセッション）で実行される20。このSSHセッション内で psmux new-session や zellij を実行すると、マルチプレクサのプロセスは確かに生成され動作するが、ローカルPCの物理ディスプレイ上にはいかなるウィンドウも表示されない。この状態こそが「孤児（Headless）」であり、ユーザーの要求に反する状態である。

したがって、SSH経由で発行されたコマンドが、現在ローカルPCにログインしているユーザーのアクティブなデスクトップ（Session 1等の対話型セッション）上に、強制的にGUIのWindows Terminal (wt.exe) ウィンドウを描画・展開するメカニズム（IPC: プロセス間通信）を構築する必要がある。

## **手法1: タスクスケジューラ (schtasks) を利用したGUI強制スポーン**

Windowsのセキュリティ境界（Session Isolation）を正規の手段で越え、アクティブなデスクトップにGUIを表示させる最も確実な方法は、タスクスケジューラAPIをコマンドラインから操作することである23。

iPhoneからのSSH接続時、バックグラウンドでマルチプレクサのセッションを立ち上げた直後に、以下の schtasks コマンド群を実行するスクリプトを仕込む。

PowerShell

\# 1\. 1回限り実行されるタスクを作成し、アクティブユーザーの権限でwt.exeを起動するようスケジュール  
schtasks /create /SC ONCE /TN "SpawnTerminal" /TR "wt.exe psmux attach \-t dev" /ST 00:00

\# 2\. スケジュールされた時間を待たずに、即座にタスクを強制実行  
schtasks /run /TN "SpawnTerminal"

\# 3\. 実行完了後、不要になったタスク設定を削除  
schtasks /delete /TN "SpawnTerminal" /F

この処理により、リモートのiPhoneからの指示をトリガーとして、ローカルPCの物理ディスプレイ上に突然Windows Terminalのウィンドウがポップアップし、既にiPhone側で作成された dev セッションに自動的にアタッチされる。これにより、「スマホから立ててもローカルにウィンドウが出る」という要件が完全に満たされる23。

## **手法2: wt.exe コマンドライン引数による既存ウィンドウの遠隔操作**

Windows Terminalには、既存のウィンドウプロセスに対して外部からコマンドを送信するための強力なCLIオプション \--window (-w) が実装されている25。もしローカルPC上でWindows Terminalが既に1つでも起動している場合（最小化されていても可）、この機能を用いて対象のウィンドウ内に新しいタブやペインを強制的に生成できる。

iPhoneのSSHセッションから以下のコマンドを発行する：

PowerShell

wt.exe \-w 0 new-tab psmux attach \-t dev

ここで \-w 0 は「最も最近使用された（MRU: Most Recently Used）Windows Terminalのウィンドウ」を指定する特別なフラグである25。このコマンドが実行されると、既存のローカルターミナルウィンドウに新しいタブが追加され、そこで psmux attach が実行される25。この手法は schtasks よりもオーバーヘッドが少なく、ユーザーが普段使っているターミナルアプリケーションの内部に自然にセッションを統合できるため、「意識せずに普通にターミナルを立ち上げる」という理念に極めて近い。

## **Claude Codeのリモートコントロールモデルの分析と適用**

ユーザーは理想的な操作感のメタファーとして「Claude Codeみたいなやつ」と表現している。この概念を解剖し、本アーキテクチャにどのように統合されるかを分析する。

## **Claude Code Remote Controlのアーキテクチャ**

Anthropicが提供するClaude Codeの「Remote Control」機能は、ローカルPC上で動作しているAIコーディングエージェントのセッションを、スマートフォンや別のPCのブラウザからリアルタイムに監視し、操作することを可能にする6。

* **ローカル実行と環境の維持:** クラウドベースの開発環境とは異なり、Claude Codeはユーザーのローカルマシン上で実行され続ける。ファイルシステム、Gitのコンテキスト、MCP (Model Context Protocol) サーバーへのアクセス権はすべてローカルPCに依存している6。  
* **通信メカニズム:** ローカルで起動されたCLIプロセスは、Anthropicのサーバーに対してアウトバウンドのHTTPSコネクション（リレー）を確立する28。リモートのデバイス（iPhoneなど）はこのリレーサーバーを介してローカルプロセスとメッセージをやり取りする。このため、ローカルマシンのファイアウォールにインバウンドポート（SSH用の22番ポートなど）を開ける必要がない28。  
* **完全な同期状態:** デスクトップで開始した処理の出力が、リアルタイムにスマートフォンの画面にストリーミングされ、どちらのデバイスからでも入力を引き継ぐことができる（双方向の同期）6。

## **本システムにおける「Claude Code的体験」の具現化**

本報告書で提案するアーキテクチャ（ConPTY \+ psmux/Zellij \+ Windows OpenSSH）は、技術的な経路こそ異なるものの、Claude Codeが提供する「ローカル実行・リモートビューイング」の哲学をシェルレベルで完全に再現するものである。

1. **コンテキストの絶対的維持:** psmuxやZellijによって永続化されたセッションは、すべてローカルPC上のPowerShellプロセスとして存在する。iPhone上のTermiusから接続してコマンドを叩いたとしても、実行されるのはローカルのCPUであり、ローカルのファイルシステムに対する操作である。  
2. **シームレスなハンドオフ:** 退勤時にPCで psmux 上で長時間実行されるビルドスクリプトやAIエージェントを走らせたまま退席し、帰りの電車内でiPhoneのTermiusを開いてSSH接続し、psmux attach を実行する。すると、PCの画面に表示されているのと同じログの出力がiPhoneの画面に同期して流れ始める。  
3. **HTTPSを用いた代替アプローチ (Zellij 0.44.0):** もしSSHのポート開放や設定がセキュリティポリシー上難しい場合、Zellij 0.44.0の Terminal-to-Terminal Attach over HTTPS 機能を利用することで、Claude Codeと全く同じ「HTTPSリレーを通じたターミナル同期」を実現できる16。これにより、TailscaleなどのVPNルーターと組み合わせることで、SSHを介さずにWebベースでセッションを引き継ぐことが可能になる30。ただし、ユーザーがクライアントとして「Termiusの同質性」を求めているため、本筋としてはOpenSSHクライアントを用いたPTYフォワーディングが主軸となる。

## **モバイルクライアント（iPhone/Termius）の同質性とUX**

スマートフォン側からターミナルを操作する際、ローカルのWindows Terminalと同質の体験（Homogeneity）を得るためには、ターミナルエミュレータのプロトコル解釈と入出力の最適化が不可欠である。

## **VTシーケンスとANSIエスケープコードの透過性**

ローカルのWindows Terminalは、ConPTYが生成するVT100/VT220互換のエスケープシーケンスを解釈してテキストや色を描画する31。iPhone上のTermiusもまた、強力なVT互換ターミナルエミュレータを搭載している32。 SSHを通じて送られてくるデータストリームは純粋なテキストとエスケープシーケンスであるため、ローカルのWindows Terminalで設定されているPowerShellのプロンプト（Oh My Posh等によるカスタマイズ）、構文ハイライト、Zellij/psmuxのステータスバーやペインの境界線は、iPhoneの画面上でもピクセルパーフェクトに再現される。これにより視覚的な「同質性」が担保される。

## **クリップボードの同期（OSC 52）**

デバイスをまたいだ作業において致命的なストレスとなるのが、クリップボードの分断である。マルチプレクサ内でコピーしたテキストが、ローカルPCのクリップボードに入るのか、iPhoneのクリップボードに入るのかという問題である。

Zellij等のモダンなマルチプレクサは「OSC 52」と呼ばれるANSIエスケープシーケンスをサポートしている33。これは、ターミナル側からターミナルエミュレータ（クライアント）のシステムクリップボードに直接テキストを書き込むためのプロトコルである。 iPhoneからTermiusで接続している際に、Zellijのコピーモードでテキストを選択すると、ZellijはOSC 52シーケンスを生成してTermiusに送信する。Termiusがこれを受信すると、そのテキストはiPhoneのネイティブクリップボードに格納される33。逆にPCの前にいるときは、Windowsのクリップボードに格納される。この機能により、リモートとローカルの境界が消滅し、ユーザーはどのデバイスを操作しているかを意識する必要がなくなる。

## **キーストロークと人間工学**

psmuxは Ctrl+b などのプレフィックスキーを多用する13。物理キーボードがないiPhoneにおいては、Termiusが提供するオンスクリーンキーボードの拡張行（Ctrl, Alt, Tab, Escなどの修飾キーが配置された行）が必須となる。TermiusのUIはこれらの修飾キーをワンタップでホールドできるため、Ctrl+b に続く d （デタッチ）や % （ペイン分割）の入力も極めてスムーズに行える。Zellijの Ctrl+p や Ctrl+t を用いたモード切り替えパラダイムも、Termiusのインターフェースと相性が良い19。

## **統合ワークフローのシナリオ定義**

ここまでのアーキテクチャコンポーネント（ConPTY, psmux/Zellij, OpenSSH, wt.exe IPC）を統合し、ユーザーが想定する2つの主要なユーザーストーリーを定義する。

## **シナリオA: PCで作業を開始し、スマートフォンで引き継ぐ（退勤時）**

1. **ローカルでの作業開始:** ユーザーは出社し、Windows Terminalを開く。意識することなくエイリアスの tmux（実体は psmux）または zellij \-s dev を入力し、セッションを開始する2。  
2. **作業の進行:** ペインを分割し、一方のペインでWebサーバーを稼働させ、もう一方のペインでPowerShellスクリプトを編集する。  
3. **ハンドオフ（退勤）:** ユーザーはターミナルウィンドウを開いたまま、あるいは Ctrl+b d でセッションをデタッチして（ウィンドウは開いたまま）オフィスを出る13。プロセスはバックグラウンドで永続化されている。  
4. **モバイルでの再開:** 帰宅途中の電車内で、サーバーのエラーログを確認する必要が生じた。iPhoneでTermiusを開き、Windows PCにSSH接続する。  
5. **セッションの同期:** Termius上で psmux attach または zellij attach dev を実行する。瞬時に、オフィスで開いていた画面と全く同じペイン構成、同じログ出力がiPhoneに表示される。iPhoneからコマンドを打ち込むと、オフィスのPC画面上でもリアルタイムに文字が入力されていくのが確認できる（完全な同期）。

## **シナリオB: スマートフォンから準備を開始し、PCでコンテキストを拾う（出勤前）**

このシナリオは、ローカルPCにまだウィンドウが存在しない状態から始まるため、「孤児化させない」ためのアーキテクチャが稼働する。

1. **モバイルでの初期化:** 朝、出勤前にカフェでiPhoneのTermiusを開き、自宅のWindows PCにSSH接続する。  
2. **セッションの起動とGUIスポーンのトリガー:** ユーザーはTermius上で、あらかじめ作成しておいたPowerShell関数（例: Start-SyncSession \-Name prep）を実行する。  
3. **内部プロセスの実行:** この関数は内部的に以下の処理を順次実行する。  
   * psmux new-session \-d \-s prep （バックグラウンドで新しいマルチプレクサセッションを作成）13  
   * wt.exe \-w 0 new-tab psmux attach \-t prep （ローカルのWindows Terminalにコマンドを送信し、新しいタブを開いて該当セッションにアタッチさせる）25  
   * （もしWindows Terminalが起動していなければ、schtasks を用いてデスクトップ上に wt.exe を強制起動する）23  
   * 最後に、Termius自身も psmux attach \-t prep を実行して画面に入り込む。  
4. **作業の準備:** ユーザーはiPhoneからGitのPullを行い、ビルドコマンドを走らせておく。  
5. **PCでの作業再開:** ユーザーが自宅のデスクに到着すると、PCの物理モニター上には**既にWindows Terminalのウィンドウが立ち上がっており**、iPhoneで行っていたビルドの完了画面が表示されている。ユーザーはiPhoneをポケットにしまい、そのままPCのキーボードで作業をシームレスに継続する。

このシナリオBの実現により、「セッションは残っていればローカルのウィンドウがある」「孤児とか見失ったりしない」という厳しい要件が完全にクリアされる。

## **セカンドオーダーおよびサードオーダーの波及効果**

この「ローカルWindowsでのネイティブターミナル同期」というアーキテクチャがもたらす影響は、単一個人の利便性向上にとどまらず、より広範なシステム運用や開発パラダイムに波及効果（Ripple Effects）をもたらす。

## **セカンドオーダー効果：クラウド依存の低減とリソースの局所最適化**

通常、複数のデバイスから同じ開発環境にアクセスするためには、AWS EC2やGitHub Codespacesなどのクラウド開発環境（CDE: Cloud Development Environments）を構築することが定石とされてきた。しかし、本アーキテクチャにより、ローカルのWindows PC自体が高度な「パーソナルクラウドサーバー」として機能するようになる。

これにより、クラウドのランニングコストが削減されるだけでなく、ローカルマシンが持つ強力なGPUリソースや、社内ネットワーク内のセキュアなデータベースへの直接アクセス権限を、外部からiPhone経由で安全に活用できるようになる。ローカル環境のエッジコンピューティング化への回帰である。

## **サードオーダー効果：AIエージェントの非同期運用と監視パラダイムの変化**

ユーザーが言及している「Claude Code」や、その他の自律型AIコーディングエージェント（AutoGPT、OpenDevinなど）の普及により、ターミナルの役割は「人間がコマンドを打ち込む場所」から「AIが長時間の自律タスクを実行する場所」へと変化しつつある18。 これらのエージェントは数時間単位でコードの生成とテストを繰り返すため、人間はPCの前に張り付いている必要がなくなる。本アーキテクチャ（マルチプレクサ \+ リモートアタッチ \+ ローカルGUI強制描画）を構築しておくことで、開発者はエージェントにタスクを委譲してPCから離れ、時折iPhoneからTermiusを開いて進捗を監視し、エージェントが承認（プロンプトの入力）を求めてきたときだけiPhoneから指示を返す、という非同期型の新しい労働スタイルが確立される。 AIのプロセスはローカルPCのウィンドウ上に視覚的に存在し続けているため、いつでもデスクに戻って物理キーボードで介入できる。これは「ヒューマン・イン・ザ・ループ（Human-in-the-loop）」のワークフローを、場所の制約から完全に解放するものである。

## **ネットワーク耐性とセキュリティへの影響**

モバイルネットワークは本質的に不安定であり、移動中のSSH接続は頻繁に切断される。従来の単純なSSHセッションでは、接続が切断されると実行中のプロセス（ビルドやデータ転送など）も終了してしまう（SIGHUPの送信）という脆弱性があった。 しかし、psmuxやZellijといったマルチプレクサのレイヤーを挟むことで、プロセスはWindows側のConPTYバックグラウンドに永続化されるため、iPhone側のTermiusの通信が切断されても一切のデータ喪失が発生しない35。 さらに、Claude CodeのRemote Control機能がAnthropicのサーバーを経由するHTTPSリレーであるのに対し6、本アーキテクチャ（OpenSSHベース）はサードパーティの外部サーバーを一切経由しない。すべてのI/OはローカルPCとiPhone間で直接エンドツーエンドで暗号化されるため、企業内の機密コードや認証情報が外部のテレメトリに漏洩するリスクをゼロに抑えつつ、高度なリモート操作性を担保できる。

## **アーキテクチャ構築の技術的要件と推奨設定**

本報告書のシステムを実環境にデプロイするための具体的な技術要件と推奨設定を以下にまとめる。

## **1\. Windows OSおよびシェル環境**

* **対象OS:** Windows 10 (Build 1809以降) または Windows 11。ConPTY APIを利用するため、可能な限り最新のビルドが推奨される2。  
* **シェル:** PowerShell 7.x (pwsh.exe)。従来のWindows PowerShell (5.1) よりも、クロスプラットフォーム対応とエスケープシーケンスの処理能力に優れるため、ネイティブ環境のベースとして最適である2。  
* **ターミナルエミュレータ:** Windows Terminal (wt.exe)。複数タブの管理や、前述の \-w コマンドによる外部からのGUI操作に対応している唯一の公式モダンターミナルである25。

## **2\. リモートアクセスレイヤー**

* **OpenSSH Server:** Windowsの「オプション機能」からインストール可能なネイティブのOpenSSH Serverを使用する36。サービス（sshd）を自動起動に設定し、パスワード認証を無効化し、公開鍵認証（Ed25519など）のみを許可するセキュアな構成とする39。  
* **ネットワークトンネリング (オプション):** 自宅やオフィスのルーターでポート22を開放することのリスクを避けるため、TailscaleやCloudflare Tunnelsのようなオーバーレイネットワーク・メッシュVPNを導入し、iPhoneとPC間で安全なP2P接続を確立することが強く推奨される30。

## **3\. マルチプレクシングエンジンの選定と設定**

* **psmuxの利用:** 既存の tmux の使用経験があり、シンプルな運用を好む場合は winget install psmux で導入する2。\~/.psmux.conf を作成し、プレフィックスキーやステータスバーを好みにカスタマイズする1。  
* **Zellijの利用:** よりグラフィカルで、iPhone側のタッチ操作によるペインのリサイズや、将来的なWebブラウザ経由での直接アタッチ（HTTPS）を見据える場合はZellij 0.44.0以降を採用する14。

## **4\. 自動化スクリプトの配置（IPCブリッジ）**

* PowerShellのプロファイル ($PROFILE) に、リモートからのセッション初期化とGUIスポーンを同時に行うカスタム関数を定義しておく。  
* 以下は概念的なラッパースクリプトの例である。

PowerShell

function Start-RemoteSyncSession {  
    param (  
        \[string\]$SessionName \= "sync"  
    )  
    \# セッションが存在するか確認し、なければ作成  
    psmux has\-session \-t $SessionName 2\>$null  
    if ($LASTEXITCODE \-ne 0) {  
        psmux new-session \-d \-s $SessionName  
        \# セッションを新規作成した場合、ローカルのWindows Terminalに描画を命令  
        \# wt.exeが起動している場合はそれにタブを追加し、起動していない場合は新しく立ち上げる  
        wt.exe \-w 0 new-tab psmux attach \-t $SessionName 2\>$null  
        if ($LASTEXITCODE \-ne 0) {  
            \# wt.exeへの命令が失敗（ウィンドウが存在しない）した場合、タスクスケジューラで強制起動  
            schtasks /create /SC ONCE /TN "SpawnTerminal" /TR "wt.exe psmux attach \-t $SessionName" /ST 00:00 /F \> $null  
            schtasks /run /TN "SpawnTerminal" \> $null  
            schtasks /delete /TN "SpawnTerminal" /F \> $null  
        }  
    }  
    \# 呼び出し元（iPhone/Termius側）のターミナルをセッションにアタッチ  
    psmux attach \-t $SessionName  
}

このスクリプトをiPhoneのTermiusからSSHログインした直後に実行（あるいはTermiusの「Snippets」機能で自動実行32）することで、完全な自動化が達成される。

## **結論**

ユーザーの要求する「Windows PCのローカル環境とiPhoneからのリモート環境のターミナルレベルでの完全同期」「WSLを使用しないPowerShellネイティブ環境」「孤児プロセスの防止とローカルGUIの確実な表示」「Claude Codeのようなコンテキストの引き継ぎと体験の同質性」は、最新のWindowsアーキテクチャの組み合わせによって、一切の妥協なく実現可能である。

このソリューションは、以下の3つの主要コンポーネントによって構成される。

1. **ConPTYに基づくネイティブマルチプレクサ（psmux / Zellij）**：これにより、WSLを排除した純粋なPowerShell環境で、セッションの永続化とマルチデバイスからの同時アタッチ・コンテキスト共有を実現する12。  
2. **Windows OpenSSH ServerとTermiusの連携**：標準的なVTシーケンスとOSC 52クリップボード同期を用いることで、モバイル環境でもPCの前にいるかのような同質的でシームレスな操作感を提供する32。  
3. **wt.exe のCLI制御とタスクスケジューラによるIPC**：バックグラウンドのリモートセッションから、アクティブなデスクトップセッションに対して強制的にWindows TerminalのGUIをスポーン・フックさせることで、「セッションを見失う」という課題を根本から解決する23。

本報告書で詳述したアーキテクチャは、単一の物理的なワークステーションを、ユーザーの移動やデバイスの制約に縛られない「普遍的なコンピュートハブ」へと進化させる。クラウド環境への依存から脱却し、ローカルネイティブのパフォーマンスを維持したまま、次世代の分散型・非同期型ワークフロー（AIエージェントの遠隔監視など）を構築するための強固な基盤となる。

#### **引用文献**

1. psmux \- crates.io: Rust Package Registry, 3月 30, 2026にアクセス、 [https://crates.io/crates/psmux/0.1.0](https://crates.io/crates/psmux/0.1.0)  
2. psmux/psmux: Tmux on Windows Powershell \- tmux for PowerShell, Windows Terminal, cmd.exe. Includes psmux, pmux, and tmux commands. This is native Powershell Tmux designed for Windows in Rust · GitHub, 3月 30, 2026にアクセス、 [https://github.com/psmux/psmux](https://github.com/psmux/psmux)  
3. Make a half-decent dev environment in Windows without WSL | by Jose Garcia \- Medium, 3月 30, 2026にアクセス、 [https://medium.com/@jogarcia/make-a-half-decent-dev-environment-in-windows-without-wsl-7e3672d2ef00](https://medium.com/@jogarcia/make-a-half-decent-dev-environment-in-windows-without-wsl-7e3672d2ef00)  
4. PSMUX: Native tmux for PowerShell — split panes, sessions, detach/attach — no WSL needed \- Reddit, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/PowerShell/comments/1r1b26l/psmux\_native\_tmux\_for\_powershell\_split\_panes/](https://www.reddit.com/r/PowerShell/comments/1r1b26l/psmux_native_tmux_for_powershell_split_panes/)  
5. Use tmux for PowerShell in Windows Terminal \- \~iany/, 3月 30, 2026にアクセス、 [https://blog.iany.me/2026/01/use-tmux-for-powershell-in-windows-terminal/](https://blog.iany.me/2026/01/use-tmux-for-powershell-in-windows-terminal/)  
6. Continue local sessions from any device with Remote Control \- Claude Code Docs, 3月 30, 2026にアクセス、 [https://code.claude.com/docs/en/remote-control](https://code.claude.com/docs/en/remote-control)  
7. Claude Code Remote Control: Run Your Terminal from Your Phone (2026 Guide) | NxCode, 3月 30, 2026にアクセス、 [https://www.nxcode.io/resources/news/claude-code-remote-control-mobile-terminal-handoff-guide-2026](https://www.nxcode.io/resources/news/claude-code-remote-control-mobile-terminal-handoff-guide-2026)  
8. Claude Code Remote Control: A Guide For Beginners \- DataCamp, 3月 30, 2026にアクセス、 [https://www.datacamp.com/tutorial/claude-code-remote-control](https://www.datacamp.com/tutorial/claude-code-remote-control)  
9. Creating a Pseudoconsole session \- Windows Console \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session](https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session)  
10. Windows Command-Line: Introducing the Windows Pseudo Console (ConPTY), 3月 30, 2026にアクセス、 [https://devblogs.microsoft.com/commandline/windows-command-line-introducing-the-windows-pseudo-console-conpty/](https://devblogs.microsoft.com/commandline/windows-command-line-introducing-the-windows-pseudo-console-conpty/)  
11. Introducing the Windows Pseudo Console (ConPty) \- Hacker News, 3月 30, 2026にアクセス、 [https://news.ycombinator.com/item?id=17768641](https://news.ycombinator.com/item?id=17768641)  
12. PSMUX for IT Admins \- Tmux Natively on Powershell \- Opensource : r/it \- Reddit, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/it/comments/1rirre0/psmux\_for\_it\_admins\_tmux\_natively\_on\_powershell/](https://www.reddit.com/r/it/comments/1rirre0/psmux_for_it_admins_tmux_natively_on_powershell/)  
13. r/CLI \- PSMUX \- Tmux for Powershell, the only Terminal Multiplexer you need for Windows, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/CLI/comments/1qz637t/psmux\_tmux\_for\_powershell\_the\_only\_terminal/](https://www.reddit.com/r/CLI/comments/1qz637t/psmux_tmux_for_powershell_the_only_terminal/)  
14. Releases · zellij-org/zellij \- GitHub, 3月 30, 2026にアクセス、 [https://github.com/zellij-org/zellij/releases](https://github.com/zellij-org/zellij/releases)  
15. Zellij 0.44.0 released: native Windows support, expanded CLI capabilities, read-only tokens, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/zellij/comments/1s1c4dq/zellij\_0440\_released\_native\_windows\_support/](https://www.reddit.com/r/zellij/comments/1s1c4dq/zellij_0440_released_native_windows_support/)  
16. Zellij 0.44.0: Remote Sessions, Windows Support, CLI Automation, 3月 30, 2026にアクセス、 [https://zellij.dev/news/remote-sessions-windows-cli/](https://zellij.dev/news/remote-sessions-windows-cli/)  
17. Share your Terminal with Multiple Cursors \- Zellij, 3月 30, 2026にアクセス、 [https://zellij.dev/news/multiplayer-sessions/](https://zellij.dev/news/multiplayer-sessions/)  
18. Zellij 0.44 released: expanded CLI capabilities, native Windows support, read-only auth tokens : r/commandline \- Reddit, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/commandline/comments/1s1cset/zellij\_044\_released\_expanded\_cli\_capabilities/](https://www.reddit.com/r/commandline/comments/1s1cset/zellij_044_released_expanded_cli_capabilities/)  
19. tmux Learning Curve Too Steep? Zellij Out-of-Box, Floating Panes, Layouts | X-CMD | zellij, 3月 30, 2026にアクセス、 [https://www.x-cmd.com/install/zellij/](https://www.x-cmd.com/install/zellij/)  
20. Opening native graphical application from remote shell · Issue \#998 · PowerShell/Win32-OpenSSH \- GitHub, 3月 30, 2026にアクセス、 [https://github.com/PowerShell/Win32-OpenSSH/issues/998](https://github.com/PowerShell/Win32-OpenSSH/issues/998)  
21. Create Process with Interactive GUI from Remote for Local User Sessions with OpenSSH, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/answers/questions/675551/create-process-with-interactive-gui-from-remote-fo](https://learn.microsoft.com/en-us/answers/questions/675551/create-process-with-interactive-gui-from-remote-fo)  
22. Execute command on remote computer and show UI to logged on user \- Server Fault, 3月 30, 2026にアクセス、 [https://serverfault.com/questions/637743/execute-command-on-remote-computer-and-show-ui-to-logged-on-user](https://serverfault.com/questions/637743/execute-command-on-remote-computer-and-show-ui-to-logged-on-user)  
23. can I ssh to Windows, start a command and let it run even when I log out? \- Stack Overflow, 3月 30, 2026にアクセス、 [https://stackoverflow.com/questions/59073083/can-i-ssh-to-windows-start-a-command-and-let-it-run-even-when-i-log-out](https://stackoverflow.com/questions/59073083/can-i-ssh-to-windows-start-a-command-and-let-it-run-even-when-i-log-out)  
24. Command prompt with System rights using Schtasks, Ncat and Metame | by Mark Mo, 3月 30, 2026にアクセス、 [https://medium.com/@markmotig/command-prompt-with-system-rights-using-schtasks-ncat-and-metame-d2d333a710aa](https://medium.com/@markmotig/command-prompt-with-system-rights-using-schtasks-ncat-and-metame-d2d333a710aa)  
25. Using command line arguments for Windows Terminal \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows/terminal/command-line-arguments](https://learn.microsoft.com/en-us/windows/terminal/command-line-arguments)  
26. Windows Terminal Preview 1.7 Release \- Microsoft Developer Blogs, 3月 30, 2026にアクセス、 [https://devblogs.microsoft.com/commandline/windows-terminal-preview-1-7-release/](https://devblogs.microsoft.com/commandline/windows-terminal-preview-1-7-release/)  
27. Custom actions and keybindings in Windows Terminal \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows/terminal/customize-settings/actions](https://learn.microsoft.com/en-us/windows/terminal/customize-settings/actions)  
28. Claude Code Remote Control: Complete Guide to Coding from Any Device (2026), 3月 30, 2026にアクセス、 [https://blog.laozhang.ai/en/posts/remote-control-claude-code](https://blog.laozhang.ai/en/posts/remote-control-claude-code)  
29. Using PSExec with Windows Terminal \- Out of Office Hours, 3月 30, 2026にアクセス、 [https://oofhours.com/2020/12/08/using-psexec-with-windows-terminal/](https://oofhours.com/2020/12/08/using-psexec-with-windows-terminal/)  
30. Does there exist a "cliënt consumer" type system for zellij sessions in remotes? \- Reddit, 3月 30, 2026にアクセス、 [https://www.reddit.com/r/zellij/comments/1h07qax/does\_there\_exist\_a\_cli%C3%ABnt\_consumer\_type\_system/](https://www.reddit.com/r/zellij/comments/1h07qax/does_there_exist_a_cli%C3%ABnt_consumer_type_system/)  
31. nux-mux — command-line utility in Rust // Lib.rs, 3月 30, 2026にアクセス、 [https://lib.rs/crates/nux-mux](https://lib.rs/crates/nux-mux)  
32. Termius | Cross-platform SSH Client and SFTP GUI with Android App \- YouTube, 3月 30, 2026にアクセス、 [https://www.youtube.com/watch?v=SXg-dFYP9KA](https://www.youtube.com/watch?v=SXg-dFYP9KA)  
33. FAQ \- Zellij User Guide, 3月 30, 2026にアクセス、 [https://zellij.dev/documentation/faq.html](https://zellij.dev/documentation/faq.html)  
34. All | Search powered by Algolia, 3月 30, 2026にアクセス、 [https://hn.algolia.com/?query=Workflow%20in%20tmux\&type=story\&dateRange=all\&sort=byDate\&storyText=false\&prefix\&page=0](https://hn.algolia.com/?query=Workflow+in+tmux&type=story&dateRange=all&sort=byDate&storyText=false&prefix&page=0)  
35. Mastering Tmux: The Terminal Multiplexer Every Developer Should Know \- DEV Community, 3月 30, 2026にアクセス、 [https://dev.to/govindup63/mastering-tmux-the-terminal-multiplexer-every-developer-should-know-3ko2](https://dev.to/govindup63/mastering-tmux-the-terminal-multiplexer-every-developer-should-know-3ko2)  
36. Get started with OpenSSH Server for Windows \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh\_install\_firstuse](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_install_firstuse)  
37. An overview on Windows Terminal | Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows/terminal/](https://learn.microsoft.com/en-us/windows/terminal/)  
38. Tutorial: SSH in Windows Terminal \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/windows/terminal/tutorials/ssh](https://learn.microsoft.com/en-us/windows/terminal/tutorials/ssh)  
39. PowerShell Remoting Over SSH \- Microsoft Learn, 3月 30, 2026にアクセス、 [https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ssh-remoting-in-powershell?view=powershell-7.6](https://learn.microsoft.com/en-us/powershell/scripting/security/remoting/ssh-remoting-in-powershell?view=powershell-7.6)