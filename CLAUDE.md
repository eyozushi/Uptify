# Uptify - CLAUDE.md

## このファイルについて
Claude Codeがプロジェクトを理解するための地図。実装前に必ず読むこと。

---

## アプリの概要

**Uptify** は「自分の人生をアルバムとして作る」習慣化アプリ。

### コアコンセプト
- **Spotifyのような音楽アプリのUI/UX**で習慣化をサポート
- アルバム = 自分の「理想像」やプロジェクト
- タスク = アルバムの「曲」
- タスクを「再生」して、完了したら記録する
- **最終ゴール：アプリなしでも習慣化できること**

### 設計原則（絶対に守ること）
1. **Spotifyライクなデザインを崩さない**
2. **シンプルさを保つ**（機能を増やすよりUXを洗練させる）
3. **アニメーションは慎重に扱う**（こだわりがあるため、勝手に変更しない）
4. **ボタンは増やさない**（ジェスチャーで対応する）

---

## 技術スタック

- **Flutter**（iOS専用・現在のリリース対象）
- **SharedPreferences**（データ保存）
- **firebase_core** + **firebase_messaging**（FCM通知・バックグラウンド配信保証）
- **flutter_local_notifications**（トリガー通知のみ・ローカル挙動が必要なため維持）
- **palette_generator**（アルバムカバーから色を抽出）
- **image_picker**（画像選択）
- **Cloud Functions for Firebase**（朝・夜の通知スケジューリング）

### 通知の使い分け（重要）
| 用途 | 方式 | 理由 |
|---|---|---|
| 朝の通知 | FCM（Cloud Functions） | アプリ未起動でも確実に届く |
| 夜の通知 | FCM（Cloud Functions） | 同上 |
| トリガー通知 | flutter_local_notifications | 5秒後自動再生などローカル挙動が必要 |

---

## プロジェクト構造

```
lib/
├── main.dart                  # Firebase初期化追加済み
├── main_wrapper.dart          # ★ アプリの心臓部。状態管理の中心・Deep Link遷移ハンドラあり
├── models/
│   ├── task_item.dart         # タスクのデータモデル
│   ├── single_album.dart      # シングルアルバムのデータモデル
│   ├── lyric_note_item.dart   # メモのデータモデル
│   └── ...
├── screens/
│   ├── home_screen.dart       # ホーム画面
│   ├── player_screen.dart     # ★ 音楽プレイヤー風のタスク実行画面
│   ├── settings_screen.dart   # アルバム・タスク設定画面
│   ├── album_detail_screen.dart # アルバム詳細画面
│   └── ...
├── services/
│   ├── data_service.dart      # データの読み書き
│   ├── notification_service.dart # 通知管理（FCM受信 + ローカル通知を統合）
│   ├── task_completion_service.dart # タスク完了の記録
│   └── ...
└── widgets/
    ├── completion_dialog.dart  # タスク完了ダイアログ
    └── ...
```

---

## アーキテクチャ

### 状態管理
**MainWrapper**がアプリ全体の状態を管理する。

```
MainWrapper
├── HomeScreen
├── PlayerScreen        ← タスク実行
├── AlbumDetailScreen   ← アルバム詳細
├── SettingsScreen      ← 設定
└── ChartsScreen        ← 統計
```

PlayerScreenはMainWrapperから状態を受け取り、変化をコールバックで返す設計。

### 通知ID体系
```dart
AutoPlayNotificationSystem.AUTO_PLAY_BASE = 20000  // 自動再生用
AutoPlayNotificationSystem.NORMAL_BASE = 30000     // 通常モード用
// 40000番台はトリガー通知用に予約済み
// FCM通知はIDなし（Firebase管理）
```

### Deep Link ペイロード設計
通知の `data` フィールドに以下のパラメータを含める：

```json
{
  "screen": "trigger",     // トリガー通知 → PlayerScreen（トリガーページ）
  "screen": "morning",     // 朝通知 → Morning Check-in画面（今後実装）
  "screen": "evening"      // 夜通知 → Evening Review画面（今後実装）
}
```

`main_wrapper.dart` の `_handleNotificationNavigation()` でルーティング。

### データの流れ
```
SharedPreferences ← DataService ← MainWrapper ← PlayerScreen
FCM（Cloud Functions） → APNs → デバイス → NotificationService → MainWrapper
```

---

## PlayerScreenの構造（重要）

### ページ構成
```
ライフドリームアルバム: 理想像ページ(index=-1) → タスク1 → タスク2 → タスク3 → タスク4
シングルアルバム:      タスク1(index=0) → タスク2 → タスク3 → ...
```

### スワイプナビゲーション
- 横スワイプでページ切り替え
- `_currentIndex`で現在のページを管理
- `_dragDistance`と`_swipeController`でアニメーション制御

### アルバム背景色
- `palette_generator`でアルバムカバーから色を抽出
- `_dominantColor`をグラデーション背景に使用
- MainWrapperの`_currentAlbumColor`と同期

---

## TaskItemのデータモデル

```dart
class TaskItem {
  final String id;
  final String title;
  final String description;
  final Color color;
  final int duration;          // 分単位
  final String? assistUrl;     // 外部リンク
  final List<LyricNoteItem>? lyricNotes;  // メモ
  // ... completionHistory等
}
```

---

## 通知システム（現状）

### FCM（朝・夜通知）
- `firebase_messaging` で受信
- フォアグラウンド / バックグラウンド / 終了状態の3パターン対応
- Cloud Functions でスケジュール送信（朝・夜の固定時間）
- 個人データ（朝の入力内容など）は**Firestoreに保存しない・SharedPreferencesのみ**

### ローカル通知（トリガー通知）
- `flutter_local_notifications` で管理
- バックグラウンド時のタスク完了通知が主な用途
- iOSのみ対応
- 5秒後自動再生などローカル挙動のためFCMへ移行しない

---

## 実装中・実装済みの機能

### トリガー通知（ほぼ完成）
詳細は `trigger_feature_spec.md` を参照。

- 各タスクに1つのトリガーを設定できる
- トリガー = 日常の習慣（歯磨き、食事など）
- 設定した時間に通知を送る
- 通知からアプリを開くとトリガーページが「終わりかけ」で表示
- 5秒後にタスクが自動再生される

### Morning / Evening Check-in（今後実装）
- 朝通知タップ → Morning Check-in画面（`screen: "morning"`）
  - 今日の理想像（自由入力）
  - やらないことを決める（1〜3個）
  - 今日の最優先タスク（任意）
- 夜通知タップ → Evening Review画面（`screen: "evening"`）
  - 朝の理想を表示して振り返り
  - タスク達成確認（自動集計）
  - 明日へ一言（翌朝通知に表示）
- データは**SharedPreferencesのみ**（Firestoreは使わない）

---

## やってはいけないこと

- PlayerScreenのスワイプアニメーションを勝手に変更しない
- `_dominantColor`の抽出ロジックを変更しない
- MainWrapperの状態管理の構造を大きく変えない
- 既存の通知ID範囲（20000〜39999）を使わない
- UIにボタンを追加しない（ジェスチャーで解決する）
- Spotifyライクなデザインコンセプトを崩す変更をしない
- 朝・夜の入力データをFirestoreや外部サーバーに送らない（SharedPreferencesのみ）
- トリガー通知をFCMに移行しない（ローカル挙動が必要）

---

## 開発時の注意

- 変更前に必ずGitでコミットしてから作業する
- 1機能ずつ実装してテストする
- 不明な点は実装前に確認する（勝手に判断しない）
- `flutter analyze`は絶対に実行しない（タイムアウトするため）
- `flutter build`も実行しない
- コードの確認は対象ファイルを読むだけにする
- ビルド・解析はユーザーが手動で行う