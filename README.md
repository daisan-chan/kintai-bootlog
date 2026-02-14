# PC Boot/Shutdown Daily Summary (PowerShell)

Windows の `System` イベントログから、指定月の日別「起動/終了」サマリを TSV（タブ区切り）で出力するツールです。  
出力は標準出力へ表示し、既定でクリップボードにもコピーします（Teams 貼り付け向け）。

## 前提
- OS: Windows 10 / Windows 11
- PowerShell: Windows PowerShell 5.1 以上

## ファイル
- `Export-BootLog.ps1`: 本体スクリプト
- `DESIGN.md`: 詳細設計

## 実行例
実行ポリシー回避と実行を1行で行う（Windows向けワンライナー）

```powershell
Set-ExecutionPolicy -Scope Process Bypass; .\Export-BootLog.ps1
```

当月を出力（既定: クリップボードへコピーあり）

```powershell
.\Export-BootLog.ps1
```

指定月（YYYYMM）を出力

```powershell
.\Export-BootLog.ps1 -YearMonth 202602
```

クリップボードコピーなしで出力のみ

```powershell
.\Export-BootLog.ps1 -NoClipboard
```

異常系イベント（41/6008）を集計対象から除外

```powershell
.\Export-BootLog.ps1 -NoAnomaly
```

## Teams へ貼り付ける手順
1. PowerShell でスクリプトを実行します（既定で TSV 全体がクリップボードにコピーされます）。
2. Teams の投稿欄にカーソルを置いて貼り付けます（`Ctrl + V`）。
3. 列が崩れないよう、スクリプトの出力以外の行を貼り付けないでください。

## 実行ポリシーで動かない場合
セッション限定で一時的に回避して実行します。

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\Export-BootLog.ps1
```

## エラー時の確認ポイント
- `-YearMonth` は `YYYYMM` 形式（例: `202602`）で指定する
- イベントログ取得エラーが出る場合は、管理者権限の PowerShell で再実行する
- クリップボードエラー時は `-NoClipboard` を付けて実行する
