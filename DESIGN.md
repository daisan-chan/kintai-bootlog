# DESIGN.md — PC Boot/Shutdown Daily Summary (PowerShell)

## 1. 目的
Windows PC の System イベントログから、指定した月（YYYYMM）の「起動/終了」情報を日別に集計し、Teams へ貼り付けやすい TSV（タブ区切り）で出力する。
出力は標準出力に表示し、既定でクリップボードへ自動コピーする。

## 2. 前提・対象
- 対象 OS: Windows 10 / Windows 11
- PowerShell: Windows PowerShell 5.1 以上を想定
- 対象ログ: Windows Event Log の `System`

## 3. 非目的
- 勤怠確定（本ツールは参考データ）
- ネットワーク送信・自動アップロード
- 起動1回=1レコード等の高度な推定・補正（深夜跨ぎ補正など）

## 4. 成果物
- `Export-BootLog.ps1` : 本体
- `README.md` : 実行手順（Teams貼り付け運用）
- `.gitignore` : 生成物など除外（必要最小限）
- （任意）`tests/Test-Cases.md` : 手動テスト観点

## 5. 入力仕様（パラメータ）
- `-YearMonth <string>`
  - 形式: `YYYYMM`（例: `202602`）
  - 省略時: 当月（実行日時の年月）
  - 不正値（桁数違い/数字以外/13月など）はエラー終了し、使用例を表示する
- `-NoClipboard`（switch）
  - 指定時: クリップボードコピーを行わない（標準出力のみ）
- `-NoAnomaly`（switch）
  - 指定時: 異常系イベント（41/6008）を集計対象から外す（既定は含める）

## 6. ログ取得仕様
### 6.1 取得対象ログ
- `LogName = "System"`

### 6.2 イベントID定義
- 起動イベント群 `BootEvents`: `EventId ∈ {6005, 12}`
- 終了イベント群 `ShutdownEvents`: `EventId ∈ {6006, 13}`
- 異常系イベント群 `AnomalyEvents`（既定ON、`-NoAnomaly`でOFF）: `EventId ∈ {41, 6008}`

### 6.3 対象期間（Start/End）
- 対象月: `YearMonth = YYYYMM`
- `StartTime`: 対象月1日 00:00:00（ローカル時刻）
- `EndTime`: 翌月1日 00:00:00（ローカル時刻、排他的）
- 例: `202602` → `2026-02-01 00:00:00` 〜 `2026-03-01 00:00:00`

### 6.4 取得方法
- `Get-WinEvent -FilterHashtable` を使用し、以下で抽出する:
  - `LogName`
  - `Id`（対象イベントID配列）
  - `StartTime`
  - `EndTime`

## 7. 日別集計仕様
### 7.1 日別集計値
日付 `D`（YYYY-MM-DD）について：
- `BootTime(D)`:
  - `BootEvents` の `TimeCreated` の最大（Max）
  - ない場合は `null`
- `ShutdownTime(D)`:
  - `ShutdownEvents` の `TimeCreated` の最小（Min）
  - ない場合は `null`
- `BootEventIds(D)`:
  - その日観測された `BootEvents` の `EventId` を重複排除し昇順で `,` 連結
  - ない場合 `-`
- `ShutdownEventIds(D)`:
  - その日観測された `ShutdownEvents` の `EventId` を重複排除し昇順で `,` 連結
  - ない場合 `-`
- `AnomalyEventIds(D)`:
  - （既定ON）その日観測された `AnomalyEvents` の `EventId` を重複排除し昇順で `,` 連結
  - （NoAnomaly時）常に `-`

### 7.2 Status の決定表（仕様確定）
| 条件 | Status |
|---|---|
| BootTime(D) が存在 かつ ShutdownTime(D) が存在 | OK |
| BootTime(D) が存在 かつ ShutdownTime(D) が存在しない | NoShutdown |
| BootTime(D) が存在しない かつ ShutdownTime(D) が存在 | NoBoot |
| BootTime(D) が存在しない かつ ShutdownTime(D) が存在しない | NoData |

※ `NoBoot` は「前日からの連続稼働」「再起動なし」「ログ欠損」等があり得る。勤怠の否定ではない。

## 8. 出力仕様（TSV）
### 8.1 出力方針
- TSV（タブ区切り）1表のみ出力（前後にサマリ行やWARNING行を出さない）
- 既定で出力全体（ヘッダ＋全行）を `Set-Clipboard` でクリップボードにコピー
- Teams貼り付け時の列ズレを避けるため、追加行は出さない

### 8.2 ヘッダ（英語固定）
`Date\tBootTime\tShutdownTime\tStatus\tBootEventIds\tShutdownEventIds\tAnomalyEventIds\tMachineName\tUserName\tNote`

### 8.3 各列仕様
- `Date`: `YYYY-MM-DD`
- `BootTime`, `ShutdownTime`:
  - ローカル時刻 `HH:mm`（24時間表記）
  - 値がない場合は `-`
- `BootEventIds`, `ShutdownEventIds`, `AnomalyEventIds`:
  - 存在しない場合 `-`
- `MachineName`: `$env:COMPUTERNAME`（常に出力）
- `UserName`: `$env:USERNAME`（常に出力）
- `Note`:
  - `Status != OK` の場合は必ず WARN を入れる
    - NoShutdown → `WARN: Shutdown missing`
    - NoBoot → `WARN: Boot missing`
    - NoData → `WARN: No events found`
  - `AnomalyEventIds != "-"` の場合は `ANOMALY:41/6008 detected` を追記
  - 複数要素は `; `（セミコロン＋スペース）で連結

例：
- `WARN: Shutdown missing; ANOMALY:41/6008 detected`

## 9. エラー処理
- `-YearMonth` が不正 → エラー終了（正しい例を表示）
- `Get-WinEvent` 取得失敗（権限等）→ エラー終了（原因と対処ヒントを表示）
- 取得件数0でも、日別集計は `NoData` として月内日数分出力する（運用上、欠損が見えるため）

## 10. 手動テスト観点（要点）
- `-YearMonth` 省略で当月が出る
- `-YearMonth 202602` 等で指定月が出る
- `-NoClipboard` でコピーされない
- `-NoAnomaly` で `AnomalyEventIds` が常に `-` になり、Noteに ANOMALY が出ない
- OK以外の日は Note に WARN が入り、TSV表の前後に余計な行が出ない（列ズレ防止）
