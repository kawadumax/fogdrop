# Windows では PowerShell、Linux/Mac では bash を自動選択する
set shell := ["bash", "-c"]
set windows-shell := ["powershell.exe", "-NoLogo", "-Command"]

# プロジェクトのデフォルトタスク
default:
    @just --list

# ==========================================
# Global Commands
# ==========================================

# プロジェクト全体の依存関係を取得する
deps: app-deps

# プロジェクト全体のキャッシュとビルド成果物を削除する
clean: app-clean

# プロジェクト全体のフォーマットを実行する
format: app-format

# プロジェクト全体のテストを実行する
test: app-test

# ==========================================
# App Commands (Flutter)
# ==========================================

# エミュレータ（Pixel_9a）を起動する
app-launch-emulator:
    cd app ; flutter emulators --launch Pixel_9a

# 起動中のエミュレータを安全に停止する
app-stop-emulator:
    adb emu kill

# Androidアプリをデバッグ実行する
app-run-android:
    cd app ; flutter run -d android

# 実機とWi-Fi経由でペアリングする（例: just app-adb-pair 192.168.1.5:38123）
app-adb-pair ip_port:
    adb pair {{ ip_port }}

# 実機とWi-Fi経由で接続する（例: just app-adb-connect 192.168.1.5:41234）
app-adb-connect ip_port:
    adb connect {{ ip_port }}

# Android向けのAPKをビルドする
app-build-apk:
    cd app ; flutter build apk

# アプリのコードフォーマットを実行する
app-format:
    dart format app/lib

# アプリの依存関係の取得とpubspecの更新を行う
app-deps:
    cd app ; flutter pub get

# アプリのキャッシュとビルド成果物を削除する
app-clean:
    cd app ; flutter clean

# アプリのテストを実行する
app-test:
    cd app ; flutter test

# 見た目の決めごと（デザイントークン）が守られているか確かめる
app-design-check:
    cd app ; flutter test test/design
