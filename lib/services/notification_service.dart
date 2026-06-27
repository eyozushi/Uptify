// services/notification_service.dart - 自動再生通知拡張版（エラー修正）
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'dart:io';
import 'dart:math';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  // 🔔 通知応答のコールバック
  Function(NotificationResponse)? _onNotificationResponse;

  // 🆕 自動再生用の通知ID範囲
  static const int taskTransitionBaseId = 5000;
  static const int albumCompletionBaseId = 6000;
  static const int progressUpdateBaseId = 7000;
  static const int motivationalBaseId = 8000;

  // 🆕 睡眠スケジュール通知のID
static const int bedtimeNotificationId = 9000;
static const int wakeUpNotificationId = 9001;

  // トリガー通知のID範囲
  static const int triggerBaseId = 40000;
  static int triggerNotificationId(String taskId) =>
      triggerBaseId + taskId.hashCode.abs() % 10000;

  // 初期化
Future<bool> initialize() async {
  if (_isInitialized) return true;

  try {
    // タイムゾーンデータベースを初期化
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Tokyo'));
    
    // Android設定
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    
    // iOS設定 - フォアグラウンド通知を有効化
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestSoundPermission: true,
      requestBadgePermission: true,
      requestAlertPermission: true,
      requestCriticalPermission: false,
      defaultPresentAlert: true,
      defaultPresentSound: true,
      defaultPresentBadge: true,
    );

    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    // 事前に設定されたコールバックがあれば使用、なければデフォルト
    final callback = _onNotificationResponse != null 
        ? (NotificationResponse response) {
            print('🔔 通知タップ検出: ${response.payload}');
            _onNotificationTapped(response);
          }
        : _onNotificationTapped;

    final bool? result = await _notifications.initialize(
      settings,
      onDidReceiveNotificationResponse: callback,
    );

    _isInitialized = result ?? false;
    
    if (_isInitialized) {
      await _requestPermissions();
      print('✅ NotificationService初期化完了: $_isInitialized');
    }
    
    return _isInitialized;
  } catch (e) {
    print('❌ NotificationService初期化エラー: $e');
    return false;
  }
}


  // 権限要求（iOS/Android両対応）
  Future<void> _requestPermissions() async {
    try {
      if (Platform.isIOS) {
        final bool? result = await _notifications
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
              critical: false,
            );
        print('✅ iOS通知権限要求結果: $result');
      } else if (Platform.isAndroid) {
        final status = await Permission.notification.request();
        print('✅ Android通知権限要求結果: $status');
      }
    } catch (e) {
      print('❌ 通知権限要求エラー: $e');
    }
  }

  // 通知タップ時の処理
  void _onNotificationTapped(NotificationResponse response) {
    print('🔔 通知がタップされました: ${response.payload}');
    print('🔔 アクション種別: ${response.actionId}');
    
    // 外部コールバックがあれば実行
    _onNotificationResponse?.call(response);
  }

  // 通知応答コールバックを設定
void setNotificationResponseCallback(Function(NotificationResponse) callback) {
  _onNotificationResponse = callback;
  
  // 既に初期化済みの場合は再初期化してコールバックを有効化
  if (_isInitialized) {
    print('🔧 通知応答コールバック設定のため再初期化中...');
    _reinitializeWithCallback();
  }
}

// コールバック設定のための再初期化
Future<void> _reinitializeWithCallback() async {
  try {
    // Android設定
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    
    // iOS設定 - フォアグラウンド通知を有効化
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestSoundPermission: true,
      requestBadgePermission: true,
      requestAlertPermission: true,
      requestCriticalPermission: false,
      defaultPresentAlert: true,
      defaultPresentSound: true,
      defaultPresentBadge: true,
    );

    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    // 新しいコールバックで再初期化
    await _notifications.initialize(
      settings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );
    
    print('✅ 通知応答コールバック設定完了');
  } catch (e) {
    print('❌ 通知応答コールバック設定エラー: $e');
  }
}

  // 権限チェックと取得
  Future<bool> checkAndRequestPermissions() async {
    if (Platform.isAndroid) {
      if (await Permission.notification.isDenied) {
        final status = await Permission.notification.request();
        return status.isGranted;
      }
      return true;
    } else if (Platform.isIOS) {
      final bool? result = await _notifications
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
      return result ?? false;
    }
    return true;
  }

  // 🆕 タスク切り替え通知（自動再生用）
  Future<void> showTaskTransitionNotification({
    required String completedTaskTitle,
    required String nextTaskTitle,
    required String albumName,
    required int currentTaskNumber,
    required int totalTasks,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    try {
      final notificationId = taskTransitionBaseId + currentTaskNumber;
      final title = '🔄 Next Task';
      final body = '"$completedTaskTitle" done!\n▶️ Now playing "$nextTaskTitle"... ($currentTaskNumber/$totalTasks)';
      
      // 🔧 修正: constを削除し、通常のインスタンスとして作成
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'auto_play_transition_channel',
        'Auto-play Task Switch',
        channelDescription: 'Task switch notifications during auto-play',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        ongoing: false,
        autoCancel: true,
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(
          body,
          htmlFormatBigText: false,
          htmlFormatContentTitle: false,
        ),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.active,
      );

      // 🔧 修正: constを削除
      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        notificationId,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      
      print('✅ タスク切り替え通知表示成功: $completedTaskTitle → $nextTaskTitle');
    } catch (e) {
      print('❌ タスク切り替え通知表示エラー: $e');
    }
  }

  // 🆕 アルバム完了通知（自動再生用）
  Future<void> showAlbumCompletionNotification({
    required String albumName,
    required int totalTasks,
    required int totalDurationMinutes,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    try {
      final notificationId = albumCompletionBaseId;
      final title = '🎉 Album Complete!';
      final body = 'All $totalTasks tasks in "$albumName" are done!\n⏱️ Total time: ${totalDurationMinutes} min\n\nWere you able to complete them?';
      
      // 🔧 修正: constを削除し、アクションを動的に作成
      final androidActions = <AndroidNotificationAction>[
        AndroidNotificationAction(
          'album_completion_all_success',
          '✅ All done!',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          'album_completion_partial_success',
          '🔶 Partially done',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          'album_completion_retry',
          '🔄 Try again',
          showsUserInterface: true,
        ),
      ];
      
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'auto_play_completion_channel',
        'Auto-play Complete',
        channelDescription: 'Notification when album auto-play finishes',
        importance: Importance.max,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        ongoing: false,
        autoCancel: false,
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(
          body,
          htmlFormatBigText: false,
          htmlFormatContentTitle: false,
        ),
        actions: androidActions,
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        notificationId,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      
      print('✅ アルバム完了通知表示成功: $albumName');
    } catch (e) {
      print('❌ アルバム完了通知表示エラー: $e');
    }
  }



// notification_service.dart の NotificationService クラス内に追加
Future<NotificationAppLaunchDetails?> getNotificationAppLaunchDetails() async {
  try {
    return await _notifications.getNotificationAppLaunchDetails();
  } catch (e) {
    print('❌ 通知起動詳細取得エラー: $e');
    return null;
  }
}

  // 🆕 進捗更新通知（自動再生中の励まし通知）
  Future<void> showProgressUpdateNotification({
    required String currentTaskTitle,
    required int currentTaskNumber,
    required int totalTasks,
    required String albumName,
    required int elapsedMinutes,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    try {
      final notificationId = progressUpdateBaseId + currentTaskNumber;
      final progressPercentage = ((currentTaskNumber / totalTasks) * 100).round();
      final title = '📈 Progress Update ($progressPercentage%)';
      final body = '"$currentTaskTitle" in progress...\n🎯 $currentTaskNumber/$totalTasks tasks done\n⏱️ Elapsed: ${elapsedMinutes} min';
      
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'auto_play_progress_channel',
        'Auto-play Progress',
        channelDescription: 'Progress updates during auto-play',
        importance: Importance.low,
        priority: Priority.low,
        showWhen: true,
        enableVibration: false,
        playSound: false,
        ongoing: true,
        autoCancel: true,
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(
          body,
          htmlFormatBigText: false,
          htmlFormatContentTitle: false,
        ),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: false,
        presentSound: false,
        interruptionLevel: InterruptionLevel.passive,
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        notificationId,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      
      print('✅ 進捗更新通知表示成功: $currentTaskTitle ($progressPercentage%)');
    } catch (e) {
      print('❌ 進捗更新通知表示エラー: $e');
    }
  }

  // 🆕 励まし通知（自動再生中のモチベーション向上）
  Future<void> showMotivationalNotification({
    required String message,
    required String albumName,
    required int currentTaskNumber,
    required int totalTasks,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    try {
      final notificationId = motivationalBaseId + DateTime.now().millisecond % 1000;
      final title = '💪 You\'re crushing it!';
      final body = '$message\n\n🎯 $currentTaskNumber/$totalTasks tasks done\n"$albumName" — almost there!';
      
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'auto_play_motivation_channel',
        'Auto-play Motivation',
        channelDescription: 'Motivational messages during auto-play',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        ongoing: false,
        autoCancel: true,
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(
          body,
          htmlFormatBigText: false,
          htmlFormatContentTitle: false,
        ),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.active,
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        notificationId,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      
      print('✅ 励まし通知表示成功: $message');
    } catch (e) {
      print('❌ 励まし通知表示エラー: $e');
    }
  }

  // 基本通知を表示
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'habit_breaker_channel',
      'Habit Improvement',
      channelDescription: 'Periodic notifications to support habit building',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _notifications.show(
        id,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      print('✅ 通知表示成功: $title');
    } catch (e) {
      print('❌ 通知表示エラー: $e');
    }
  }

  // アクションボタン付き通知を表示
  Future<void> showNotificationWithActions({
    required int id,
    required String title,
    required String body,
    String? payload,
    List<AndroidNotificationAction>? androidActions,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    // 🔧 修正: デフォルトアクションもconstを削除
    final defaultActions = <AndroidNotificationAction>[
      AndroidNotificationAction(
        'action_yes',
        '✅ Yes',
        showsUserInterface: true,
      ),
      AndroidNotificationAction(
        'action_no',
        '❌ No',
        showsUserInterface: true,
      ),
    ];

    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'task_completion_channel',
      'Task Completion',
      channelDescription: 'Achievement confirmation when a task is completed',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      actions: androidActions ?? defaultActions,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _notifications.show(
        id,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      print('✅ アクションボタン付き通知表示成功: $title');
    } catch (e) {
      print('❌ アクションボタン付き通知表示エラー: $e');
    }
  }

  // タスク完了通知
Future<void> showTaskCompletionNotification({
  required int id,
  required String taskTitle,
  required String albumName,
  String? payload,
}) async {
  if (!_isInitialized) {
    print('❌ NotificationServiceが初期化されていません');
    return;
  }

  try {
    // 🆕 既存の同じIDの通知をキャンセル（重複防止）
    await cancelNotification(id);
    
    // 🆕 少し待機してからキャンセルが完了するのを確保
    await Future.delayed(const Duration(milliseconds: 100));
    
    final title = 'Task Playback Complete!';
    final body = '"$taskTitle" was played. Did you complete this task?';
    
    final taskActions = <AndroidNotificationAction>[
      AndroidNotificationAction(
        'task_completion_yes',
        '✅ Done it!',
        showsUserInterface: true,
      ),
      AndroidNotificationAction(
        'task_completion_no',
        '❌ Not yet',
        showsUserInterface: true,
      ),
      AndroidNotificationAction(
        'task_completion_open',
        '📱 Open App',
        showsUserInterface: true,
      ),
    ];
    
    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'task_completion_channel',
      'Task Completion',
      channelDescription: 'Achievement confirmation when a task is completed',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      ongoing: false,
      autoCancel: true,
      actions: taskActions,
      // 🆕 追加: タグを設定して同じタスクの通知を置き換える
      tag: 'task_completion_$taskTitle',
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.active,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(
      id,
      title,
      body,
      notificationDetails,
      payload: payload,
    );
    
    print('✅ タスク完了通知表示成功: $taskTitle (ID: $id)');
    
  } catch (e) {
    print('❌ タスク完了通知表示エラー: $e');
    rethrow;
  }
}

  // 遅延通知をスケジュール
  Future<void> scheduleDelayedNotification({
    required int id,
    required String title,
    required String body,
    required Duration delay,
    String? payload,
    bool withActions = false,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    await cancelNotification(id);

    // 🔧 修正: アクションを動的に作成
    List<AndroidNotificationAction>? actions;
    if (withActions) {
      actions = [
        AndroidNotificationAction(
          'task_completion_yes',
          '✅ Done it!',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          'task_completion_no',
          '❌ Not yet',
          showsUserInterface: true,
        ),
      ];
    }

    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      withActions ? 'task_completion_channel' : 'habit_breaker_channel',
      withActions ? 'Task Completion' : 'Habit Improvement',
      channelDescription: withActions ? 'Achievement confirmation when a task is completed' : 'Periodic notifications to support habit building',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      actions: actions,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      final scheduledDate = tz.TZDateTime.now(tz.local).add(delay);
      
      await _notifications.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        notificationDetails,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      
      print('✅ 遅延通知スケジュール成功: ${delay.inMinutes}分後');
    } catch (e) {
      print('❌ 遅延通知スケジュールエラー: $e');
    }
  }

  // 毎日同じ時刻に繰り返す通知をスケジュール（アプリ未起動でも継続）
  Future<void> scheduleDailyNotification({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    String? payload,
  }) async {
    if (!_isInitialized) {
      print('❌ NotificationServiceが初期化されていません');
      return;
    }

    await cancelNotification(id);

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'habit_breaker_channel',
      'Habit Improvement',
      channelDescription: 'Periodic notifications to support habit building',
      importance: Importance.high,
      priority: Priority.high,
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      final now = tz.TZDateTime.now(tz.local);
      var scheduledDate = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      if (scheduledDate.isBefore(now)) {
        scheduledDate = scheduledDate.add(const Duration(days: 1));
      }

      await _notifications.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        notificationDetails,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: payload,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );

      print('✅ 毎日定期通知スケジュール成功: $hour:${minute.toString().padLeft(2, '0')}');
    } catch (e) {
      print('❌ 毎日定期通知スケジュールエラー: $e');
    }
  }

  // 通知をキャンセル
  Future<void> cancelNotification(int id) async {
    try {
      await _notifications.cancel(id);
      print('✅ 通知キャンセル成功: ID=$id');
    } catch (e) {
      print('❌ 通知キャンセルエラー: $e');
    }
  }

  // すべての通知をキャンセル
  Future<void> cancelAllNotifications() async {
  try {
    await _notifications.cancelAll();
    print('✅ すべての通知をキャンセルしました');
  } catch (e) {
    print('❌ 通知一括キャンセルエラー: $e');
  }
}



  // 🆕 自動再生関連の通知をすべてキャンセル
  Future<void> cancelAutoPlayNotifications() async {
  try {
    // タスク切り替え通知をキャンセル
    for (int i = 0; i < 20; i++) {
      await cancelNotification(taskTransitionBaseId + i);
    }
    
    // アルバム完了通知をキャンセル
    await cancelNotification(albumCompletionBaseId);
    
    // 進捗更新通知をキャンセル
    for (int i = 0; i < 20; i++) {
      await cancelNotification(progressUpdateBaseId + i);
    }
    
    // 🆕 睡眠スケジュール通知もキャンセル
    await cancelNotification(bedtimeNotificationId);
    await cancelNotification(wakeUpNotificationId);
    
    print('✅ 自動再生関連通知をすべてキャンセルしました');
  } catch (e) {
    print('❌ 自動再生通知キャンセルエラー: $e');
  }
}

/// 睡眠スケジュール通知をキャンセル
Future<void> cancelSleepScheduleNotifications() async {
  try {
    await cancelNotification(bedtimeNotificationId);
    await cancelNotification(wakeUpNotificationId);
    print('✅ 睡眠スケジュール通知をキャンセルしました');
  } catch (e) {
    print('❌ 睡眠スケジュール通知キャンセルエラー: $e');
  }
}

/// 睡眠スケジュール通知のテスト
Future<void> testSleepScheduleNotifications() async {
  try {
    print('🧪 睡眠スケジュール通知テスト開始');
    
    // 就寝通知をテスト
    await showBedtimeNotification(
      message: getRandomBedtimeMessage(),
      payload: 'test_bedtime',
    );
    
    await Future.delayed(const Duration(seconds: 3));
    
    // 起床通知をテスト
    await showWakeUpNotification(
      message: getRandomWakeUpMessage(),
      payload: 'test_wakeup',
    );
    
    print('✅ 睡眠スケジュール通知テスト完了');
  } catch (e) {
    print('❌ 睡眠スケジュール通知テストエラー: $e');
  }
}



  // アクティブな通知一覧を取得
  Future<List<ActiveNotification>> getActiveNotifications() async {
    try {
      final notifications = await _notifications.getActiveNotifications();
      return notifications;
    } catch (e) {
      print('❌ アクティブ通知取得エラー: $e');
      return [];
    }
  }

  // 通知チャンネルを作成（Android用）
  Future<void> createNotificationChannels() async {
  if (!Platform.isAndroid) return;

  try {
    // 習慣改善通知チャンネル
    const AndroidNotificationChannel habitChannel = AndroidNotificationChannel(
      'habit_breaker_channel',
      'Habit Improvement',
      description: 'Periodic notifications to support habit building',
      importance: Importance.high,
    );

    // タスク完了通知チャンネル
    const AndroidNotificationChannel taskChannel = AndroidNotificationChannel(
      'task_completion_channel',
      'Task Completion',
      description: 'Achievement confirmation when a task is completed',
      importance: Importance.high,
    );

    // 自動再生切り替え通知チャンネル
    const AndroidNotificationChannel autoPlayTransitionChannel = AndroidNotificationChannel(
      'auto_play_transition_channel',
      'Auto-play Task Switch',
      description: 'Task switch notifications during auto-play',
      importance: Importance.high,
      enableVibration: true,
      playSound: true,
    );

    // 自動再生完了通知チャンネル
    const AndroidNotificationChannel autoPlayCompletionChannel = AndroidNotificationChannel(
      'auto_play_completion_channel',
      'Auto-play Complete',
      description: 'Notification when album auto-play finishes',
      importance: Importance.max,
      enableVibration: true,
      playSound: true,
    );

    // 自動再生進捗通知チャンネル
    const AndroidNotificationChannel autoPlayProgressChannel = AndroidNotificationChannel(
      'auto_play_progress_channel',
      'Auto-play Progress',
      description: 'Progress updates during auto-play',
      importance: Importance.low,
      enableVibration: false,
      playSound: false,
    );

    // 自動再生励まし通知チャンネル
    const AndroidNotificationChannel autoPlayMotivationChannel = AndroidNotificationChannel(
      'auto_play_motivation_channel',
      'Auto-play Motivation',
      description: 'Motivational messages during auto-play',
      importance: Importance.defaultImportance,
      enableVibration: true,
      playSound: true,
    );

    // 🆕 就寝通知チャンネル
    const AndroidNotificationChannel bedtimeChannel = AndroidNotificationChannel(
      'bedtime_channel',
      'Bedtime Reminders',
      description: 'Notifications to remind you to rest',
      importance: Importance.high,
      enableVibration: true,
      playSound: true,
    );

    // 🆕 起床通知チャンネル
    const AndroidNotificationChannel wakeUpChannel = AndroidNotificationChannel(
      'wakeup_channel',
      'Wake Up Messages',
      description: 'Morning motivational messages',
      importance: Importance.max,
      enableVibration: true,
      playSound: true,
    );

    // トリガー通知チャンネル
    const AndroidNotificationChannel triggerChannel = AndroidNotificationChannel(
      'trigger_channel',
      'Trigger Notifications',
      description: 'Notifies you when a task trigger time arrives',
      importance: Importance.high,
      enableVibration: true,
      playSound: true,
    );

    final androidImplementation = _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidImplementation != null) {
      await androidImplementation.createNotificationChannel(habitChannel);
      await androidImplementation.createNotificationChannel(taskChannel);
      await androidImplementation.createNotificationChannel(autoPlayTransitionChannel);
      await androidImplementation.createNotificationChannel(autoPlayCompletionChannel);
      await androidImplementation.createNotificationChannel(autoPlayProgressChannel);
      await androidImplementation.createNotificationChannel(autoPlayMotivationChannel);
      // 🆕 睡眠スケジュール通知チャンネルを作成
      await androidImplementation.createNotificationChannel(bedtimeChannel);
      await androidImplementation.createNotificationChannel(wakeUpChannel);
      await androidImplementation.createNotificationChannel(triggerChannel);
      print('✅ 通知チャンネルを作成しました（睡眠スケジュール・トリガー対応）');
    }
  } catch (e) {
    print('❌ 通知チャンネル作成エラー: $e');
  }
}

  // 🆕 自動再生用のテスト通知シーケンス
  Future<void> testAutoPlayNotificationSequence() async {
    try {
      print('🧪 自動再生通知シーケンステスト開始');
      
      // 1. タスク切り替え通知
      await showTaskTransitionNotification(
        completedTaskTitle: 'テストタスク1',
        nextTaskTitle: 'テストタスク2',
        albumName: 'テストアルバム',
        currentTaskNumber: 2,
        totalTasks: 4,
        payload: 'type=test_transition',
      );
      
      await Future.delayed(const Duration(seconds: 3));
      
      // 2. 進捗更新通知
      await showProgressUpdateNotification(
        currentTaskTitle: 'テストタスク2',
        currentTaskNumber: 2,
        totalTasks: 4,
        albumName: 'テストアルバム',
        elapsedMinutes: 6,
        payload: 'type=test_progress',
      );
      
      await Future.delayed(const Duration(seconds: 3));
      
      // 3. 励まし通知
      await showMotivationalNotification(
        message: '順調に進んでいますね！この調子で最後まで頑張りましょう！',
        albumName: 'テストアルバム',
        currentTaskNumber: 3,
        totalTasks: 4,
        payload: 'type=test_motivation',
      );
      
      await Future.delayed(const Duration(seconds: 3));
      
      // 4. アルバム完了通知
      await showAlbumCompletionNotification(
        albumName: 'テストアルバム',
        totalTasks: 4,
        totalDurationMinutes: 12,
        payload: 'type=test_completion',
      );
      
      print('✅ 自動再生通知シーケンステスト完了');
    } catch (e) {
      print('❌ 自動再生通知シーケンステストエラー: $e');
    }
  }

  /// 就寝通知を表示
Future<void> showBedtimeNotification({
  required String message,
  String? payload,
}) async {
  if (!_isInitialized) {
    print('❌ NotificationServiceが初期化されていません');
    return;
  }

  try {
    final title = 'Bedtime Reminder';
    
    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'bedtime_channel',
      'Bedtime Reminders',
      channelDescription: 'Notifications to remind you to rest',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      ongoing: false,
      autoCancel: true,
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      styleInformation: BigTextStyleInformation(
        message,
        htmlFormatBigText: false,
        htmlFormatContentTitle: false,
      ),
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.active,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(
      bedtimeNotificationId,
      title,
      message,
      notificationDetails,
      payload: payload ?? 'bedtime_notification',
    );
    
    print('✅ 就寝通知表示成功: $message');
  } catch (e) {
    print('❌ 就寝通知表示エラー: $e');
  }
}

/// 起床通知を表示
Future<void> showWakeUpNotification({
  required String message,
  String? payload,
}) async {
  if (!_isInitialized) {
    print('❌ NotificationServiceが初期化されていません');
    return;
  }

  try {
    final title = 'Good Morning!';
    
    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'wakeup_channel',
      'Wake Up Messages',
      channelDescription: 'Morning motivational messages',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      ongoing: false,
      autoCancel: true,
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      styleInformation: BigTextStyleInformation(
        message,
        htmlFormatBigText: false,
        htmlFormatContentTitle: false,
      ),
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(
      wakeUpNotificationId,
      title,
      message,
      notificationDetails,
      payload: payload ?? 'wakeup_notification',
    );
    
    print('✅ 起床通知表示成功: $message');
  } catch (e) {
    print('❌ 起床通知表示エラー: $e');
  }
}

/// トリガー通知を毎日スケジュール
Future<void> scheduleTriggerNotification({
  required String taskId,
  required String taskTitle,
  required String triggerName,
  required String emoji,
  required TimeOfDay time,
  required int taskIndex,
  String? albumId, // nullの場合はドリームアルバム
}) async {
  if (!_isInitialized) {
    print('❌ NotificationServiceが初期化されていません');
    return;
  }

  try {
    final notificationId = triggerNotificationId(taskId);
    await cancelNotification(notificationId);

    final now = tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'trigger_channel',
      'Trigger Notifications',
      channelDescription: 'Notifies you when a task trigger time arrives',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.active,
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final albumPart = albumId != null ? '&albumId=${Uri.encodeComponent(albumId)}' : '';
    final payload = 'type=trigger&taskId=${Uri.encodeComponent(taskId)}&taskIndex=$taskIndex$albumPart';

    await _notifications.zonedSchedule(
      notificationId,
      '$emoji $triggerName',
      'Open when done. → $taskTitle',
      scheduledDate,
      notificationDetails,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );

    print('✅ トリガー通知スケジュール成功: $triggerName (${time.hour}:${time.minute.toString().padLeft(2, '0')}) ID=$notificationId');
  } catch (e) {
    print('❌ トリガー通知スケジュールエラー: $e');
  }
}

/// トリガー通知をキャンセル
Future<void> cancelTriggerNotification(String taskId) async {
  await cancelNotification(triggerNotificationId(taskId));
  print('✅ トリガー通知キャンセル: taskId=$taskId');
}

/// ランダムな就寝メッセージを取得
String getRandomBedtimeMessage() {
  final messages = [
    'Time to put your phone away and rest',
    'Good sleep helps you achieve tomorrow\'s goals',
    'Your ideal self needs quality rest tonight',
    'Let\'s end the day mindfully',
    'Sweet dreams! Tomorrow is a new opportunity',
  ];
  
  final random = Random();
  return messages[random.nextInt(messages.length)];
}

/// ランダムな起床メッセージを取得
String getRandomWakeUpMessage() {
  final messages = [
    'Good morning! Ready to conquer today?',
    'A new day to become your ideal self',
    'Let\'s make today count!',
    'Wake up and chase your dreams',
    'Rise and shine! Your goals are waiting!',
  ];
  
  final random = Random();
  return messages[random.nextInt(messages.length)];
}

// ═══════════════════════════════════════════════
  // FCM（Firebase Cloud Messaging）
  // ═══════════════════════════════════════════════

  Future<void> initializeFCM({
  required Function(Map<String, dynamic> data) onMessageTap,
}) async {
  try {
    final messaging = FirebaseMessaging.instance;

    // iOS通知権限をFirebaseからも要求
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    // ★ リスナーを最初に登録（APNsトークン取得より前）
    // バックグラウンドから通知タップで起動
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('📩 FCM通知タップ（バックグラウンドから）: ${message.data}');
      onMessageTap(message.data);
    });

    // フォアグラウンド受信
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      print('📩 FCMフォアグラウンド受信: ${message.data}');
      _showFCMNotificationLocally(message);
    });

    // 完全終了状態から通知タップで起動
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      print('📩 FCM通知タップ（終了状態から）: ${initialMessage.data}');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 300), () {
          onMessageTap(initialMessage.data);
        });
      });
    }

    // APNsトークン取得（リスナー登録後に行う）
    if (Platform.isIOS) {
      String? apnsToken;
      for (int i = 0; i < 10; i++) {
        apnsToken = await messaging.getAPNSToken();
        if (apnsToken != null) break;
        await Future.delayed(const Duration(seconds: 1));
      }
      if (apnsToken == null) {
        print('⚠️ APNsトークン取得失敗（リスナーは登録済み）');
      } else {
        print('✅ APNsトークン取得完了');
      }
    }

    // FCMトークン取得・トピック登録
    final token = await messaging.getToken();
    print('📱 FCMトークン: $token');
    await messaging.subscribeToTopic('all_users');
    print('✅ FCMトピック登録完了: all_users');

    print('✅ FCM初期化完了');
  } catch (e) {
    print('❌ FCM初期化エラー: $e');
  }
}

  // FCMメッセージをローカル通知として表示（フォアグラウンド用）
  Future<void> _showFCMNotificationLocally(RemoteMessage message) async {
    try {
      final title = message.notification?.title ?? '';
      final body = message.notification?.body ?? '';
      final screen = message.data['screen'] ?? '';

      await showNotification(
        id: 50000 + DateTime.now().millisecond,
        title: title,
        body: body,
        payload: 'screen=$screen',
      );
    } catch (e) {
      print('❌ FCMローカル通知表示エラー: $e');
    }
  }

  // Deep Linkのペイロードを解析
  // 例: 'screen=morning' → {'screen': 'morning'}
  // 例: 'type=trigger&taskId=xxx&taskIndex=0' → {'type': 'trigger', 'taskId': 'xxx', ...}
  static Map<String, String> parsePayload(String? payload) {
    if (payload == null || payload.isEmpty) return {};
    final result = <String, String>{};
    for (final part in payload.split('&')) {
      final kv = part.split('=');
      if (kv.length == 2) {
        result[Uri.decodeComponent(kv[0])] = Uri.decodeComponent(kv[1]);
      }
    }
    return result;
  }

}