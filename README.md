# Fish Cloud - 魚群パーティクル映像システム

## 概要

Fish Cloudは、DJパーティ映像演出を目的とした魚群パーティクルシステムです。音に反応する魚の群れが「生と死・繁殖」のサイクルで循環し、数を保ちつつ無制限に変化し続ける生成的映像を提供します。

## コンセプト

- **核表現**: 音に反応する魚の群れが雲のように集まったり孤立したりを繰り返す
- **トーン**: ストイックで持続的、没入的なビジュアル
- **時間特性**: 終わりなく、常に変化し続ける非定常生成
- **展示形態**: マルチスクリーン（3面程度）、100〜200インチ × 3面の壁面投影

## システム構成

### 基本構成（A案）
- **計算**: Metal Compute（MSL）で魚個体の位置・速度・ライフサイクルを並列更新
- **転送**: 毎フレーム、座標配列をTCP/UDPでProcessingへ送信
- **表示**: Processing（P3D）でPShape（POINTS）を用いた点群表示

### 拡張構成（B案）
- Metal側でレンダリング完結→Syphonサーバとして公開
- ProcessingはSyphonクライアントとして受信しUI合成

## 技術仕様

### 性能要件
- **粒子数**: 初期50,000個体、拡張時200,000個体まで対応
- **フレームレート**: FHD（1920×1080）30fpsを7時間連続稼働で維持
- **転送量**: 50,000粒子で約0.6MB/frame、30fpsで約18MB/s
- **遅延**: 音入力から映像反映まで1フレーム以内

### 機能要件
- **Metal側**: 位置更新、ライフサイクル管理、音反応処理
- **IPC層**: ローカルTCP/UDP通信、低遅延用途はUDP優先
- **Processing側**: 受信座標表示、クラスごとの色分け、カメラ制御

## 入力・出力

### 入力
- **音響**: メイン入力（スペクトル解析、RMS）
- **将来拡張**: OSC、測域センサ（Raspberry Pi送信）

### 出力
- **映像**: マルチスクリーン投影用映像
- **音響**: 出力なし（映像システムから音を出さない）

## 開発環境

- **ハードウェア**: Mac Studio（M4 Max, macOS Sequoia 15.6.1）
- **ソフトウェア**: Processing 4
- **言語**: Metal Shading Language（MSL）、Java（Processing）

## 設定 (.env)

プロジェクトルートにある `.env` で各種パラメータを上書きできます。`make` 経由の起動では `.env` が自動で読み込まれ、子プロセス（Processing/Metal Host）に環境変数として渡されます。

- 使い方:
  - `.env.example` をコピーして `.env` を作成: `cp .env.example .env`
  - 値を編集して `make dev` を実行

有効な環境変数（主要）

- `FC_BOID_COUNT`: 粒子数（既定: 512）
- `FC_WIDTH` / `FC_HEIGHT`: 画面サイズ px（既定: 960 / 640）
- `FC_ALIGN_RADIUS` / `FC_COHESION_RADIUS` / `FC_SEPARATION_RADIUS`: 近傍半径（既定: 48 / 48 / 18）
- `FC_ALIGN_WEIGHT` / `FC_COHESION_WEIGHT` / `FC_SEPARATION_WEIGHT`: 重み（既定: 0.05 / 0.01 / 0.15）
- `FC_WANDER_WEIGHT`: ノイズ重み（既定: 0.03）
- `FC_MAX_SPEED` / `FC_MIN_SPEED`: 速度クランプ（既定: 2.5 / 0.5）
- `FC_DT`: 積分ステップ（未設定時は `1.0 / FC_FPS`）
- `FC_FPS`: ホストのフレームペーシング（既定: 30）
- `FC_OUTPUT_EVERY`: Metal→Processing の出力フレーム間引き（既定: 1）
- `FC_LOG`: `1` で詳細ログ（初期パラメータと毎フレーム差分）
- `FC_SIMPLE`: `1` でデバッグ用の等速移動（GPU 書き込み確認）
- `FC_METALLIB`: 使用する `.metallib` の絶対パス（未設定時はソースからコンパイル）
- `FC_METAL_SRC`: `boids.metal` のパス（既定は `src/metal/boids.metal`）
- `FC_BOIDS_BIN`: Processing が起動する Metal ホストのパス（既定は `bin/boids_metal`）

備考

- `.env.example` には将来拡張用のキーも含まれます（OSC/AUDIO 等）。現時点で未使用のキーは動作に影響しません。

## 品質要件

- **長時間安定動作**: 7時間連続稼働
- **リカバリ**: クラッシュ時は自動再起動
- **操作不要**: 基本は無人運転
- **計測基準**: p95合計が33.3ms未満（30fps）

## 将来拡張

- 3Dモデル・スプライト表示への移行
- OSC、測域センサ入力によるオートマトン状態変化
- Syphonによるマルチアプリ連携、VJツールとの組み合わせ

## 関連ドキュメント

- 開発指示・技術要件: `docs/ai_dev.md`
- リポジトリ運用ガイド: `AGENTS.md`
- コンセプト要件書: `docs/concept.md`
- 技術仕様（詳細）: `docs/technical.md`

## プロトタイプ実行（UDP IPC）

1. `.env.example` をコピーして `.env` を作成し、必要なら `PORT` を調整。
2. Processingスケッチを起動: `make dev`
3. 送信テストを起動: `make run-sender`（Ctrl+Cで停止）

Processing側はUDPで`FCP1`ヘッダ付きの座標配列を受信して点群を描画します。

### Metal計算→UDP送信（GPU）

- ビルドと実行: `make run-metal-sender`
- 環境変数（例）:
  - `COUNT=5000 FPS=30 PORT=5005 HALF_W=960 HALF_H=540 HALF_Z=300`
  - 画面端ソフト境界: `MARGIN=80 K_IN=0.08 K_FRIC=0.12`
  - Boids: `SEP_RADIUS=16 ALI_RADIUS=48 COH_RADIUS=72 SEP_WEIGHT=1.0 ALI_WEIGHT=0.8 COH_WEIGHT=0.6`
            `CENTER_PULL=0.02 DRIFT_AMP=0.25 MAX_SPEED=2.5 MAX_FORCE=0.05 NEIGHBOR_STRIDE=4`

MetalのComputeカーネルでBoids（分離/整列/結合）＋画面端ソフト境界を計算し、毎フレームUDPでProcessingへ送信します。`NEIGHBOR_STRIDE`で近傍のサンプリング間引きを調整できます（性能/精度のトレードオフ）。

ワンコマンド実行（sh）
- `scripts/run_demo.sh`（Metalビルド→Processing起動まで自動）
- 例: `scripts/run_demo.sh --width 1920 --height 1080 -n 10000`
  - 注意: UDPは1パケット≒65KB制限があるため、送信は安全に5000点/パケットに制限しています（デフォルト）。より多くの点を送る場合はパケット分割が必要です。
    - macOS環境では実効上限が~9KB程度の場合があります。`MAX_BYTES=8000`（既定）で約660点/packet、`COUNT`は自動で抑制されます。
  - 見え方が静止に感じる場合は、速度を上げる: `INIT_SPEED=3`（初速度px/フレーム）。
  - デバッグ: CPUパターン送信に切替する旧手順の記述は廃止しました（現行はMetal直結デモ）。

## スウォーム・プロトタイプ（音反応）

- 起動: `make dev`
- 操作: `1-4` シーン切替（Cloud/Isolation/Pulse/Orbit）、`H` HUD表示、`R` リセット、`M` マイクON/OFF、`O` OSC ON/OFF
- 音入力:
  - マイク: Processingの「Sound」ライブラリを導入。
  - OSC: Processingの「oscP5」ライブラリを導入。`/audio/hi`, `/audio/mid`, `/audio/low`（0..1 float）を受信。
  - 環境変数で初期状態を制御: `AUDIO_MIC=1`、`AUDIO_OSC=1`、`AUDIO_GAIN=1.5`、`OSC_PORT=8000` など。

このプロトタイプはコンセプト（雲状集合、孤立、循環）をCPUベースで素早く検証します。境界は「画面端のソフト境界（外縁で減速→回帰）」に合わせ、描画はクラスごとにPShape(POINTS)でバッチ化。内部スウォームはデフォルトで軽量設定（INTERNAL_N=800, neighborStride=24）に調整済みです。音入力はMicとOSCをON/OFFで切替可能です。Metal計算への移行時もシーンの振る舞い・パラメータは流用できます。
