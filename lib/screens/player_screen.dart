// player_screen.dart - trigger機能対応版
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/task_item.dart';
import '../models/lyric_note_item.dart';
import '../models/reality_remaster_photo.dart';
import '../services/data_service.dart';
import '../services/task_completion_service.dart';
import '../services/audio_service.dart';
import '../widgets/completion_dialog.dart';
import 'settings_screen.dart';
import 'album_detail_screen.dart';
import 'package:palette_generator/palette_generator.dart';
import '../widgets/lyric_notes_widget.dart';
import 'reality_remaster_camera_screen.dart';

// トリガーページの種別
enum _PlayerPageType { idealSelf, trigger, task }

class _PlayerPage {
  final _PlayerPageType type;
  final int taskIndex; // idealSelfは -1、trigger/taskは実際のタスクインデックス
  const _PlayerPage({required this.type, required this.taskIndex});
}


// カスタムの太いプラスアイコンを描画するクラス
class ThickPlusPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    final center = Offset(size.width / 2, size.height / 2);
    final lineLength = size.width * 0.6;

    // 水平線
    canvas.drawLine(
      Offset(center.dx - lineLength / 2, center.dy),
      Offset(center.dx + lineLength / 2, center.dy),
      paint,
    );

    // 垂直線
    canvas.drawLine(
      Offset(center.dx, center.dy - lineLength / 2),
      Offset(center.dx, center.dy + lineLength / 2),
      paint,
    );
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}



// 🔧 新規追加：下スクロールのみ許可するカスタムPhysics
class DownOnlyScrollPhysics extends ScrollPhysics {
  const DownOnlyScrollPhysics({super.parent});

  @override
  DownOnlyScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return DownOnlyScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    // 上にスクロールしようとした時（上の余白が伸びる）を防ぐ
    if (value < position.pixels && position.pixels <= position.minScrollExtent) {
      return value - position.pixels;
    }
    // 下スクロールは許可
    if (position.maxScrollExtent <= position.pixels && position.pixels < value) {
      return value - position.pixels;
    }
    if (value < position.minScrollExtent && position.minScrollExtent < position.pixels) {
      return value - position.minScrollExtent;
    }
    if (position.pixels < position.maxScrollExtent && position.maxScrollExtent < value) {
      return value - position.maxScrollExtent;
    }
    return 0.0;
  }
}

class PlayerScreen extends StatefulWidget {
  final String idealSelf;
  final String artistName;
  final List<TaskItem> tasks;
  final String albumImagePath;
  final Uint8List? albumCoverImage;
  final bool isPlayingSingleAlbum;
  final String? playingSingleAlbumId;  // 🆕 追加：再生中のシングルアルバムID
  final VoidCallback? onDataChanged;
  final int? initialTaskIndex;
  final bool? initialIsPlaying;
  final int? initialElapsedSeconds;
  final double? initialProgress;
  final Map<String, int>? todayTaskCompletions;
  final int? forcePageIndex;
  final Function({
    int? currentTaskIndex, 
    bool? isPlaying, 
    double? progress, 
    int? elapsedSeconds,
    int? forcePageChange,
    Color? albumColor,
  })? onStateChanged;
  final VoidCallback? onClose;
  final VoidCallback? onNavigateToSettings;
  final VoidCallback? onNavigateToAlbumDetail;
  final Function(TaskItem task, bool wasSuccessful)? onTaskCompleted;
  final Function(Map<String, int>)? onCompletionCountsChanged;
   final Function(Color)? onAlbumColorChanged;
  final Color? initialColor;
  // トリガー通知からの起動時に指定するタスクインデックス
  final int? triggerTaskIndex;
  // 通知ごとに変わるカウンタ（同じtaskIndexでも毎回didUpdateWidgetを発火させるため）
  final int triggerGeneration;
  // 通常モードでプレイヤーを開くたびに変わるカウンタ（triggerMode強制クリア用）
  final int playerShowGeneration;

  const PlayerScreen({
    super.key,
    required this.idealSelf,
    required this.artistName,
    required this.tasks,
    required this.albumImagePath,
    this.albumCoverImage,
    this.isPlayingSingleAlbum = false,
    this.playingSingleAlbumId,
    this.onDataChanged,
    this.initialTaskIndex,
    this.initialIsPlaying,
    this.initialElapsedSeconds,
    this.initialProgress,
    this.forcePageIndex,
    this.todayTaskCompletions,
    this.onStateChanged,
    this.onClose,
    this.onNavigateToSettings,
    this.onNavigateToAlbumDetail,
    this.onTaskCompleted,
    this.onCompletionCountsChanged,
    this.onAlbumColorChanged,
    this.initialColor,
    this.triggerTaskIndex,
    this.triggerGeneration = 0,
    this.playerShowGeneration = 0,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();

  static bool isAtTopOfScroll(GlobalKey key) {
    final state = key.currentState as _PlayerScreenState?;
    if (state == null) return true;
    return state.isAtTop();
  }
}

class _PlayerScreenState extends State<PlayerScreen> with TickerProviderStateMixin {
  bool _isPlaying = false;
  File? _albumImage;
  Uint8List? _imageBytes;
  String _idealSelf = '';
  String _artistName = '';
  String _todayLyrics = '';
  String _aboutArtist = '';
  List<TaskItem> _tasks = [];
  bool _isForcePageChange = false;

  bool _isScrollAtTop = true;
  bool _shouldPassGestureToParent = false;

  // トリガーモード
  bool _triggerModeEnabled = false;
  int? _forcedTriggerTaskIdx; // 通知タップ時に強制表示するトリガーページのタスクIndex
  List<_PlayerPage> _pages = [];
  late AnimationController _triggerProgressController;
  static const int _triggerDurationSeconds = 60; // トリガーの基本時間は1分

  // ページ管理ヘルパー
  _PlayerPage get _currentPage => _pages.isNotEmpty
      ? _pages[_currentIndex.clamp(0, _pages.length - 1)]
      : const _PlayerPage(type: _PlayerPageType.task, taskIndex: 0);
  bool get _isCurrentIdealSelf => _currentPage.type == _PlayerPageType.idealSelf;
  bool get _isCurrentTrigger => _currentPage.type == _PlayerPageType.trigger;
  int get _currentTaskIdx => _currentPage.taskIndex;

  // 🆕 Reality Remaster関連
  Map<String, RealityRemasterPhoto?> _realityRemasterPhotos = {};


  
  late AnimationController _swipeController;
late Animation<double> _swipeAnimation;
double _dragDistance = 0.0;
bool _isDragging = false;


  int _currentIndex = 0;
  
  late AnimationController _slideController;
  late AnimationController _progressAnimationController;
  late Animation<Offset> _slideAnimation;
  int _debugFrameCount = 0;



  final DataService _dataService = DataService();
  final TaskCompletionService _taskCompletionService = TaskCompletionService();
  final AudioService _audioService = AudioService();
  
  int _elapsedSeconds = 0;
  double _currentProgress = 0.0;
  
  bool _isInitializationComplete = false;
  Map<String, int> _todayTaskCompletions = {};

  final ScrollController _contentScrollController = ScrollController(); // 🔧 追加

  bool isAtTop() {
  return _isScrollAtTop;
}
  
Color _dominantColor = Colors.black;
Color _accentColor = Colors.black;
  bool _isExtractingColors = false;


// 既存のフィールド定義の後に追加
Map<String, List<LyricNoteItem>> _taskLyricNotes = {};  // 🔧 変更: String → List<LyricNoteItem>

  @override
void initState() {
  super.initState();
  if (widget.initialColor != null) {
    _dominantColor = widget.initialColor!;
    _accentColor = widget.initialColor!;
  }
  _initializeData();
  _setupAnimations();

  _loadTaskLyricNotes();

  WidgetsBinding.instance.addPostFrameCallback((_) {
    _extractColorsFromImage();
  });

  _loadRealityRemasterPhotos();
  _cleanupOldPhotosIfNeeded();

  if (widget.todayTaskCompletions != null) {
    _todayTaskCompletions = Map.from(widget.todayTaskCompletions!);
  } else {
    _loadTodayCompletions();
  }

  if (widget.initialElapsedSeconds != null) {
    _elapsedSeconds = widget.initialElapsedSeconds!;
  }

  if (widget.initialProgress != null) {
    _currentProgress = widget.initialProgress!;
  }

  if (widget.initialIsPlaying != null) {
    _isPlaying = widget.initialIsPlaying!;
  }

  // トリガー通知から開いた場合はトリガーモードを有効化
  if (widget.triggerTaskIndex != null) {
    print('🚀 initState: triggerTaskIndex=${widget.triggerTaskIndex} → trigger mode ON');
    _triggerModeEnabled = true;
    _forcedTriggerTaskIdx = widget.triggerTaskIndex;
  }

  // ページリストを構築
  _pages = _computePages();

  // 初期ページインデックス設定
  if (widget.triggerTaskIndex != null) {
    // トリガー通知からの起動: 対応するトリガーページへ
    final targetTaskIdx = widget.triggerTaskIndex!;
    final triggerPageIdx = _pages.indexWhere(
        (p) => p.type == _PlayerPageType.trigger && p.taskIndex == targetTaskIdx);
    if (triggerPageIdx >= 0) {
      _currentIndex = triggerPageIdx;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() { _isInitializationComplete = true; });
      // 通知から開いた場合：残り5秒の位置から自動再生
      final startValue = (_triggerDurationSeconds - 7) / _triggerDurationSeconds;
      _startTriggerCountdown(autoPlay: true, startValue: startValue);
    });
  } else if (widget.initialTaskIndex != null) {
    if (widget.isPlayingSingleAlbum) {
      _currentIndex = widget.initialTaskIndex!;
    } else {
      _currentIndex = widget.initialTaskIndex! == -1 ? 0 : widget.initialTaskIndex! + 1;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() { _isInitializationComplete = true; });
      if (!_isCurrentTrigger && (_isCurrentIdealSelf || _isPlaying)) {
        _syncTaskProgressController();
      }
    });
  } else {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() { _isInitializationComplete = true; });
      if (!_isCurrentTrigger && (_isCurrentIdealSelf || _isPlaying)) {
        _syncTaskProgressController();
      }
    });
  }
}

/// ページリストを構築（トリガーモードに応じて変わる）
List<_PlayerPage> _computePages() {
  final pages = <_PlayerPage>[];
  if (!widget.isPlayingSingleAlbum) {
    pages.add(const _PlayerPage(type: _PlayerPageType.idealSelf, taskIndex: -1));
  }
  for (int i = 0; i < widget.tasks.length; i++) {
    final showTrigger = _triggerModeEnabled &&
        (widget.tasks[i].trigger != null || _forcedTriggerTaskIdx == i);
    if (showTrigger) {
      pages.add(_PlayerPage(type: _PlayerPageType.trigger, taskIndex: i));
    }
    pages.add(_PlayerPage(type: _PlayerPageType.task, taskIndex: i));
  }
  return pages;
}

/// 長押しでトリガーモードをトグル
void _onLongPress() {
  setState(() {
    // 現在どのコンテンツを見ているか記録
    final currentTaskIdx = _isCurrentIdealSelf ? -1 : _currentTaskIdx;

    _triggerModeEnabled = !_triggerModeEnabled;
    _pages = _computePages();

    // 同じコンテンツに留まるようにインデックス調整
    if (currentTaskIdx == -1) {
      _currentIndex = 0;
    } else {
      final newIdx = _pages.indexWhere(
          (p) => p.type == _PlayerPageType.task && p.taskIndex == currentTaskIdx);
      if (newIdx >= 0) _currentIndex = newIdx;
    }
    _dragDistance = 0.0;
  });
  _stopTriggerCountdown();
}

/// ダブルタップで通常ページ ↔ トリガーページを切り替え
void _onDoubleTap() {
  if (_isCurrentIdealSelf) return;

  final taskIdx = _currentTaskIdx;

  if (_isCurrentTrigger) {
    // トリガーページ → タスクページへ（トリガーモード解除）
    _stopTriggerCountdown();
    _triggerModeEnabled = false;
    _forcedTriggerTaskIdx = null;
    final pages = _computePages();
    final taskPageIdx = pages.indexWhere(
        (p) => p.type == _PlayerPageType.task && p.taskIndex == taskIdx);
    setState(() {
      _pages = pages;
      _currentIndex = taskPageIdx >= 0 ? taskPageIdx : 0;
      _dragDistance = 0.0;
    });
  } else {
    // タスクページ → トリガーページへ（プレビュー：0秒で停止、自動再生なし）
    _triggerModeEnabled = true;
    _forcedTriggerTaskIdx = taskIdx;
    final pages = _computePages();
    final triggerPageIdx = pages.indexWhere(
        (p) => p.type == _PlayerPageType.trigger && p.taskIndex == taskIdx);
    if (triggerPageIdx >= 0) {
      setState(() {
        _pages = pages;
        _currentIndex = triggerPageIdx;
        _dragDistance = 0.0;
        _isInitializationComplete = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startTriggerCountdown(autoPlay: false, startValue: 0.0);
      });
    }
  }
}

/// トリガーカウントダウン制御
/// [autoPlay]: trueなら即アニメーション開始、falseなら停止したまま（プレビュー）
/// [startValue]: 0.0〜1.0で開始位置（通知から開く場合は残り5秒 = 55/60）
void _startTriggerCountdown({bool autoPlay = true, double startValue = 0.0}) {
  final prevValue = _triggerProgressController.value;
  final clampedStart = startValue.clamp(0.0, 1.0);
  final remainingSec = (1.0 - clampedStart) * _triggerDurationSeconds;
  print('⏱️ _startTriggerCountdown: prevValue=${prevValue.toStringAsFixed(4)} startValue=${clampedStart.toStringAsFixed(4)} remainingSec=${remainingSec.toStringAsFixed(1)} autoPlay=$autoPlay');
  _triggerProgressController.stop();
  _triggerProgressController.value = clampedStart;
  if (autoPlay) {
    _triggerProgressController.forward();
  }
}

void _stopTriggerCountdown() {
  _triggerProgressController.stop();
}

/// 外部からトリガーページを直接表示させる（GlobalKey経由で呼ぶ）
void showTriggerPage(int taskIndex) {
  print('📌 showTriggerPage called: taskIndex=$taskIndex triggerCtrlValue=${_triggerProgressController.value.toStringAsFixed(4)}');
  _triggerModeEnabled = true;
  _forcedTriggerTaskIdx = taskIndex;
  final pages = _computePages();
  final triggerPageIdx = pages.indexWhere(
      (p) => p.type == _PlayerPageType.trigger && p.taskIndex == taskIndex);
  setState(() {
    _pages = pages;
    _currentIndex = triggerPageIdx >= 0 ? triggerPageIdx : 0;
    _dragDistance = 0.0;
    _isInitializationComplete = true;
  });
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      // 通知から開いた場合：残り5秒の位置から自動再生
      final startValue = (_triggerDurationSeconds - 7) / _triggerDurationSeconds;
      _startTriggerCountdown(autoPlay: true, startValue: startValue);
    }
  });
}

/// 🆕 新規追加：外部から強制更新を受け取る
void forceUpdate() {
  print('🔄 PlayerScreen: 強制更新を受信');
  setState(() {
    // タスク情報を最新化
    _tasks = List.from(widget.tasks);
  });
}

/// タスクのLyric Notesを読み込み
/// 🔧 修正: 階層構造対応
Future<void> _loadTaskLyricNotes() async {
  try {
    print('📖 Lyric Notes読み込み開始'); // 🔧 追加
    
    List<TaskItem> tasks = [];
    
    // 🔧 修正: シングルアルバムかライフドリームアルバムかで分岐
    if (widget.isPlayingSingleAlbum && widget.playingSingleAlbumId != null) {
      // シングルアルバムの場合
      final album = await _dataService.getSingleAlbum(widget.playingSingleAlbumId!);
      if (album != null) {
        tasks = album.tasks;
        print('🎵 シングルアルバムのタスク読み込み: ${tasks.length}個');
      }
    } else {
      // ライフドリームアルバムの場合
      final userData = await _dataService.loadUserData();
      
      if (userData['tasks'] != null) {
        if (userData['tasks'] is List<TaskItem>) {
          tasks = List<TaskItem>.from(userData['tasks']);
        } else if (userData['tasks'] is List) {
          tasks = (userData['tasks'] as List)
              .map((taskJson) => TaskItem.fromJson(taskJson))
              .toList();
        }
      }
      print('📖 ライフドリームアルバムのタスク読み込み: ${tasks.length}個');
    }
    
    // 🔧 修正: Lyric Notesをマップに保存（階層構造対応）
    final notes = <String, List<LyricNoteItem>>{};
    for (final task in tasks) {
      if (task.lyricNotes != null && task.lyricNotes!.isNotEmpty) {
        notes[task.id] = task.lyricNotes!;
        print('  ✓ タスク "${task.title}" (ID: ${task.id}): ${task.lyricNotes!.length}行読み込み'); // 🔧 追加
      } else {
        print('  - タスク "${task.title}" (ID: ${task.id}): メモなし'); // 🔧 追加
      }
    }
    
    if (mounted) {
      setState(() {
        _taskLyricNotes = notes;
      });
    }
    
    print('✅ Lyric Notes読み込み完了: ${notes.length}件 (シングル: ${widget.isPlayingSingleAlbum})');
  } catch (e) {
    print('❌ Lyric Notes読み込みエラー: $e');
  }
}

// 🆕 Reality Remaster写真を読み込み
  Future<void> _loadRealityRemasterPhotos() async {
    try {
      final photos = <String, RealityRemasterPhoto?>{};
      
      for (final task in _tasks) {
        final photo = await _dataService.getRealityRemasterPhoto(task.id);
        photos[task.id] = photo;
      }
      
      if (mounted) {
        setState(() {
          _realityRemasterPhotos = photos;
        });
      }
      
      print('✅ Reality Remaster写真読み込み完了: ${photos.length}件');
    } catch (e) {
      print('❌ Reality Remaster写真読み込みエラー: $e');
    }
  }

  // 🆕 古い写真をクリーンアップ（必要な場合のみ）
  Future<void> _cleanupOldPhotosIfNeeded() async {
    try {
      // 前回のクリーンアップ日時をチェック
      final prefs = await SharedPreferences.getInstance();
      final lastCleanupString = prefs.getString('reality_remaster_last_cleanup');
      
      final now = DateTime.now();
      DateTime? lastCleanup;
      
      if (lastCleanupString != null) {
        lastCleanup = DateTime.tryParse(lastCleanupString);
      }
      
      // 前回のクリーンアップが今日でない場合のみ実行
      if (lastCleanup == null || !_isSameDay(lastCleanup, now)) {
        print('🔄 Reality Remaster自動クリーンアップ実行...');
        await _dataService.cleanupOldRealityRemasterPhotos();
        await prefs.setString('reality_remaster_last_cleanup', now.toIso8601String());
        
        // クリーンアップ後、再読み込み
        await _loadRealityRemasterPhotos();
      }
    } catch (e) {
      print('❌ 自動クリーンアップチェックエラー: $e');
    }
  }
  
  // 🆕 同じ日かどうか判定
  bool _isSameDay(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
           date1.month == date2.month &&
           date1.day == date2.day;
  }

  // 🆕 Reality Remasterカメラを開く
  Future<void> _openRealityRemasterCamera() async {
    if (_isCurrentIdealSelf || _isCurrentTrigger) return;

    final actualTaskIndex = _currentTaskIdx;
    if (actualTaskIndex < 0 || actualTaskIndex >= _tasks.length) {
      return;
    }
    
    final currentTask = _tasks[actualTaskIndex];
    
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => RealityRemasterCameraScreen(
          taskId: currentTask.id,
          albumId: widget.playingSingleAlbumId,
          isSingleAlbum: widget.isPlayingSingleAlbum,
        ),
        fullscreenDialog: true,
      ),
    );
    
    // 写真が保存された場合、再読み込み
    if (result == true) {
      await _loadRealityRemasterPhotos();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 12),
                Text(
                  'Reality Remastered!',
                  style: TextStyle(fontFamily: 'Hiragino Sans'),
                ),
              ],
            ),
            backgroundColor: Color(0xFF1DB954),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  // 🆕 理想に戻す（Reality Remaster写真を削除）
  Future<void> _resetToIdeal() async {
    if (_isCurrentIdealSelf || _isCurrentTrigger) return;

    final actualTaskIndex = _currentTaskIdx;
    if (actualTaskIndex < 0 || actualTaskIndex >= _tasks.length) {
      return;
    }
    
    final currentTask = _tasks[actualTaskIndex];
    
    // 確認ダイアログ
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Reset to Ideal',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            fontFamily: 'Hiragino Sans',
          ),
        ),
        content: const Text(
          'Return to the original ideal image?',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 14,
            fontFamily: 'Hiragino Sans',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: Colors.white70,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Reset',
              style: TextStyle(
                color: Color(0xFF1DB954),
                fontWeight: FontWeight.w600,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ),
        ],
      ),
    );
    
    if (confirmed != true) return;
    
    try {
      await _dataService.deleteRealityRemasterPhoto(currentTask.id);
      await _loadRealityRemasterPhotos();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.refresh, color: Colors.white),
                SizedBox(width: 12),
                Text(
                  'Reset to Ideal',
                  style: TextStyle(fontFamily: 'Hiragino Sans'),
                ),
              ],
            ),
            backgroundColor: Color(0xFF1DB954),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      print('❌ 理想に戻すエラー: $e');
    }
  }

  @override
void didUpdateWidget(PlayerScreen oldWidget) {
  super.didUpdateWidget(oldWidget);

  // トリガー通知から起動した場合の処理（generation変化で確実に検知）
  if (widget.triggerGeneration != oldWidget.triggerGeneration && widget.triggerTaskIndex != null) {
    print('🔄 didUpdateWidget: triggerGeneration changed (${oldWidget.triggerGeneration}→${widget.triggerGeneration}) ctrlValue=${_triggerProgressController.value.toStringAsFixed(4)}');
    _stopTriggerCountdown();
    _triggerModeEnabled = true;
    _forcedTriggerTaskIdx = widget.triggerTaskIndex;
    final pages = _computePages();
    final targetIdx = widget.triggerTaskIndex!;
    final triggerPageIdx = pages.indexWhere(
        (p) => p.type == _PlayerPageType.trigger && p.taskIndex == targetIdx);
    int initialIndex = triggerPageIdx >= 0 ? triggerPageIdx : pages.indexWhere(
        (p) => p.type == _PlayerPageType.task && p.taskIndex == targetIdx);
    if (initialIndex < 0) initialIndex = 0;
    setState(() {
      _pages = pages;
      _currentIndex = initialIndex;
      _dragDistance = 0.0;
      _isInitializationComplete = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final startValue = (_triggerDurationSeconds - 7) / _triggerDurationSeconds;
        _startTriggerCountdown(autoPlay: true, startValue: startValue);
      }
    });
    return;
  }

  // タスクリストが変わったらページリストを再構築
  if (widget.tasks != oldWidget.tasks) {
    setState(() {
      _pages = _computePages();
      _currentIndex = _currentIndex.clamp(0, _pages.length - 1);
    });
  }

  if (widget.albumCoverImage != oldWidget.albumCoverImage ||
      widget.albumImagePath != oldWidget.albumImagePath) {
    _extractColorsFromImage();
  }

  // トリガーモードが外部からクリアされた場合（タスク終了通知など）
  if (widget.triggerTaskIndex != oldWidget.triggerTaskIndex &&
      widget.triggerTaskIndex == null &&
      _triggerModeEnabled) {
    _stopTriggerCountdown();
    _triggerModeEnabled = false;
    _forcedTriggerTaskIdx = null;
    final newPages = _computePages();
    setState(() {
      _pages = newPages;
      _currentIndex = _currentIndex.clamp(0, newPages.length - 1);
    });
  }

  // 通常モードでプレイヤーが開かれた場合（ダブルタップ/長押しによるtriggerModeをリセット）
  if (widget.playerShowGeneration != oldWidget.playerShowGeneration &&
      widget.triggerTaskIndex == null &&
      _triggerModeEnabled) {
    _stopTriggerCountdown();
    final savedTaskIdx = _isCurrentIdealSelf ? -1 : _currentTaskIdx;
    _triggerModeEnabled = false;
    _forcedTriggerTaskIdx = null;
    final newPages = _computePages();
    int newCurrentIndex;
    if (savedTaskIdx == -1) {
      newCurrentIndex = 0;
    } else {
      final taskPageIdx = newPages.indexWhere(
          (p) => p.type == _PlayerPageType.task && p.taskIndex == savedTaskIdx);
      newCurrentIndex = taskPageIdx >= 0 ? taskPageIdx : (newPages.length - 1).clamp(0, newPages.length - 1);
    }
    setState(() {
      _pages = newPages;
      _currentIndex = newCurrentIndex;
    });
    // プログレスバーを現在の再生状態に同期（リセットしない）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncTaskProgressController();
    });
  }

  // 強制ページ変更の処理
  if (widget.forcePageIndex != null &&
      widget.forcePageIndex != oldWidget.forcePageIndex) {
    final newPageIndex = widget.forcePageIndex!;

    _isForcePageChange = true;
    _isInitializationComplete = false;

    setState(() {
      _pages = _computePages();
      _currentIndex = newPageIndex.clamp(0, _pages.length - 1);
      _dragDistance = 0.0;
    });

    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        _isForcePageChange = false;
        _isInitializationComplete = true;
      }
    });
  }
    
  bool needsUpdate = false;
  
  if (widget.todayTaskCompletions != null && 
      widget.todayTaskCompletions != oldWidget.todayTaskCompletions) {
    needsUpdate = true;
  }
  
  
  if (widget.initialIsPlaying != null && 
      widget.initialIsPlaying != oldWidget.initialIsPlaying) {
    needsUpdate = true;
  }
  
  if (needsUpdate) {
    setState(() {
      if (widget.todayTaskCompletions != null &&
          widget.todayTaskCompletions != oldWidget.todayTaskCompletions) {
        _todayTaskCompletions = Map.from(widget.todayTaskCompletions!);
      }

      if (widget.initialIsPlaying != null &&
          widget.initialIsPlaying != oldWidget.initialIsPlaying) {
        _isPlaying = widget.initialIsPlaying!;
      }
    });
  }

  // isPlayingがfalse→trueに変わった時（バックグラウンド復帰など）アニメーションを再開
  if (!_isCurrentIdealSelf && !_isCurrentTrigger &&
      widget.initialIsPlaying == true &&
      oldWidget.initialIsPlaying != true &&
      !_progressAnimationController.isAnimating) {
    _syncTaskProgressController();
  }

  // 完了ダイアログ後などで進捗がリセットされた場合、プログレスバーを同期する
  // （_isPlaying=false のままで widget.initialProgress だけ変化するケース）
  if (!_isCurrentIdealSelf && !_isCurrentTrigger &&
      !_isPlaying &&
      widget.initialProgress != null &&
      widget.initialProgress != oldWidget.initialProgress) {
    _progressAnimationController.stop();
    _progressAnimationController.value = widget.initialProgress!.clamp(0.0, 1.0);
  }

}






/// タスクページのアニメーションを再生状態に同期する
/// [resetProgress]: trueなら進捗を0から開始（タスク切り替え時）
void _syncTaskProgressController({bool resetProgress = false}) {
  if (_isCurrentTrigger) return; // トリガーは専用コントローラーを使用

  print('🔄 _syncTaskProgressController: reset=$resetProgress | idealSelf=$_isCurrentIdealSelf | isPlaying=$_isPlaying | animating=${_progressAnimationController.isAnimating} | currentValue=${_progressAnimationController.value.toStringAsFixed(4)} | initialProgress=${widget.initialProgress?.toStringAsFixed(4)}');

  if (_isCurrentIdealSelf) {
    // idealSelf: 現在時刻から1日の終わりまでをアニメーション
    // duration は全体時間(totalMs)を設定し、forward()が残り割合を自動計算する
    _progressAnimationController.stop();
    final now = DateTime.now();
    const totalMs = 24 * 60 * 60 * 1000;
    final elapsedMs =
        (now.hour * 3600 + now.minute * 60 + now.second) * 1000 +
        now.millisecond;
    _progressAnimationController.value =
        (elapsedMs / totalMs).clamp(0.0, 1.0);
    if (elapsedMs < totalMs) {
      _progressAnimationController.duration =
          const Duration(milliseconds: 24 * 60 * 60 * 1000);
      _progressAnimationController.forward();
    }
    return;
  }

  final taskIdx = _currentTaskIdx;
  if (taskIdx < 0 || taskIdx >= widget.tasks.length) return;
  final totalMs = widget.tasks[taskIdx].duration * 60 * 1000;
  if (totalMs <= 0) return;

  if (resetProgress) {
    _progressAnimationController.stop();
    _progressAnimationController.value = 0.0;
  }

  if (_isPlaying) {
    _progressAnimationController.stop();
    if (!resetProgress) {
      _progressAnimationController.value =
          (widget.initialProgress ?? 0.0).clamp(0.0, 1.0);
    }
    // duration は全体時間(totalMs)を設定する。
    // forward() は内部で (1 - value) の割合だけ走るため、
    // duration = remainingMs にすると二重計算で速くなってしまうバグを修正。
    if (_progressAnimationController.value < 1.0) {
      _progressAnimationController.duration =
          Duration(milliseconds: totalMs);
      _progressAnimationController.forward();
    }
  } else {
    _progressAnimationController.stop();
  }
}

void _handleSwipeStart(DragStartDetails details) {
  _isDragging = true;
  _swipeController.stop();
}

void _handleSwipeUpdate(DragUpdateDetails details) {
  if (!_isDragging) return;

  final totalCount = _pages.length;

  setState(() {
    if (_currentIndex == 0 && _dragDistance + details.delta.dx > 0) {
      _dragDistance += details.delta.dx * 0.3;
    } else if (_currentIndex == totalCount - 1 && _dragDistance + details.delta.dx < 0) {
      _dragDistance += details.delta.dx * 0.3;
    } else {
      _dragDistance += details.delta.dx;
    }
  });
}

void _handleSwipeEnd(DragEndDetails details) {
  if (!_isDragging) return;
  _isDragging = false;

  final screenWidth = MediaQuery.of(context).size.width;
  final threshold = screenWidth * 0.3;
  final totalCount = _pages.length;

  if (_dragDistance > threshold && _currentIndex > 0) {
    _animateToPage(_currentIndex - 1);
  } else if (_dragDistance < -threshold && _currentIndex < totalCount - 1) {
    _animateToPage(_currentIndex + 1);
  } else {
    _resetPosition();
  }
}

void _animateToPage(int newIndex) {
  final screenWidth = MediaQuery.of(context).size.width;
  final coverSize = screenWidth - 60;
  
  final targetDistance = (newIndex - _currentIndex) * -(coverSize + 40);
  
  _swipeAnimation = Tween<double>(
    begin: _dragDistance,
    end: targetDistance,
  ).animate(CurvedAnimation(
    parent: _swipeController,
    curve: Curves.easeOut,
  ));
  
  // 🔧 削除：即座の状態更新を削除
  // setState(() {
  //   _currentIndex = newIndex;
  //   _dragDistance = 0.0;
  // });
  
  // アニメーション完了後に状態を更新
  _swipeController.forward(from: 0.0).then((_) {
    if (mounted) {
      setState(() {
        _currentIndex = newIndex;
        _dragDistance = 0.0;
      });

      // トリガーページへ遷移した場合は0秒で停止（自動再生しない）
      if (_pages.isNotEmpty &&
          newIndex < _pages.length &&
          _pages[newIndex].type == _PlayerPageType.trigger) {
        _startTriggerCountdown(autoPlay: false, startValue: 0.0);
      } else {
        _stopTriggerCountdown();
      }

      // タスクページへ遷移したらプログレスコントローラーを同期
      _syncTaskProgressController(resetProgress: true);

      // アニメーション完了後に通知
      if (_isInitializationComplete && !_isForcePageChange) {
        if (widget.onStateChanged != null) {
          final newPage = _pages.isNotEmpty && newIndex < _pages.length
              ? _pages[newIndex]
              : null;
          final taskIndex = newPage?.type == _PlayerPageType.idealSelf
              ? -1
              : (newPage?.taskIndex ?? -1);
          
          widget.onStateChanged!(
            currentTaskIndex: taskIndex,
            progress: 0.0,
            elapsedSeconds: 0,
          );
          
          print('🔧 PlayerScreen: ページ切り替え通知（アニメーション完了後） → taskIndex=$taskIndex');
        }
      }
    }
    
    // アニメーションをリセット
    _swipeController.reset();
    _swipeAnimation = Tween<double>(
      begin: 0.0,
      end: 0.0,
    ).animate(_swipeController);
  });
}
void _resetPosition() {
  _swipeAnimation = Tween<double>(
    begin: _dragDistance,
    end: 0.0,
  ).animate(CurvedAnimation(
    parent: _swipeController,
    curve: Curves.easeOut,
  ));
  
  _swipeController.forward(from: 0.0).then((_) {
    setState(() {
      _dragDistance = 0.0;
    });
    
    // 🔧 追加：アニメーションをリセット
    _swipeController.reset();
    _swipeAnimation = Tween<double>(
      begin: 0.0,
      end: 0.0,
    ).animate(_swipeController);
  });
}


  void _initializeData() {
    _idealSelf = widget.idealSelf;
    _artistName = widget.artistName;
    _tasks = List.from(widget.tasks);
    
    if (widget.albumCoverImage != null) {
      _imageBytes = widget.albumCoverImage;
    }
    
    if (!widget.isPlayingSingleAlbum) {
      _loadAdditionalData();
    }
  }

  void _setupAnimations() {
  _slideController = AnimationController(
    duration: const Duration(milliseconds: 300),
    vsync: this,
  );
  
  _slideAnimation = Tween<Offset>(
    begin: const Offset(0, 1),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _slideController,
    curve: Curves.easeInOut,
  ));
  
  _swipeController = AnimationController(
    duration: const Duration(milliseconds: 300),
    vsync: this,
  );
  
  _swipeAnimation = Tween<double>(
    begin: 0.0,
    end: 0.0,
  ).animate(CurvedAnimation(
    parent: _swipeController,
    curve: Curves.easeOut,
  ))..addListener(() {
    setState(() {});
  });

  // タスク進捗用: forward()でタスク時間全体を一定速度で走る
  _progressAnimationController = AnimationController(
    duration: const Duration(seconds: 1), // duration は _syncTaskProgressController で動的に設定
    vsync: this,
  )..addStatusListener((status) {
    print('🎬 progressAnim status: $status | value=${_progressAnimationController.value.toStringAsFixed(4)} | page=$_currentIndex | idealSelf=$_isCurrentIdealSelf');
    // アニメーション完了 = タスク時間が経過 → MainWrapperに即通知してダイアログを即表示
    if (status == AnimationStatus.completed && mounted && _isPlaying && !_isCurrentIdealSelf && !_isCurrentTrigger) {
      setState(() { _isPlaying = false; });
      widget.onStateChanged?.call(isPlaying: false, progress: 1.0);
    }
  });

  // トリガー用スムーズ進捗コントローラー（1分間）
  _triggerProgressController = AnimationController(
    duration: const Duration(seconds: _triggerDurationSeconds),
    vsync: this,
  )..addListener(() {
    setState(() {});
  })..addStatusListener((status) {
    if (status == AnimationStatus.completed && mounted) {
      // カウントダウン完了 → 次のタスクページへ自動遷移
      if (_isCurrentTrigger && _currentIndex < _pages.length - 1) {
        _animateToPage(_currentIndex + 1);
        Future.delayed(const Duration(milliseconds: 450), () {
          if (mounted && !_isPlaying && !_isCurrentTrigger) {
            setState(() { _isPlaying = true; });
            widget.onStateChanged?.call(isPlaying: true);
          }
        });
      }
    }
  });
}


  Future<void> _loadAdditionalData() async {
    final data = await _dataService.loadUserData();
    setState(() {
      _todayLyrics = data['todayLyrics'] ?? 'Live today with intention\\nStep by step, becoming your ideal self\\nSurpass who you were yesterday\\nMake this very moment shine';
      _aboutArtist = data['aboutArtist'] ?? 'The protagonist of the music that is your life. A one-of-a-kind artist who keeps creating new songs every day. Sometimes fierce, sometimes gentle — always growing. Today, you play a brand new melody.';
      
      if (!widget.isPlayingSingleAlbum && widget.albumCoverImage == null) {
        final savedImageBytes = _dataService.getSavedImageBytes();
        if (savedImageBytes != null) {
          _imageBytes = savedImageBytes;
        }
      }
    });
  }

  Future<void> _loadTodayCompletions() async {
  if (widget.todayTaskCompletions != null) {
    setState(() {
      _todayTaskCompletions = Map.from(widget.todayTaskCompletions!);
    });
    print('🔧 [DEBUG] 初期カウント（widget経由）: $_todayTaskCompletions');
    return;
  }
  
  try {
    final completions = <String, int>{};
    
    // 🔧 デバッグ: タスクリストの確認
    print('🔧 [DEBUG] _tasks.length = ${_tasks.length}');
    print('🔧 [DEBUG] widget.tasks.length = ${widget.tasks.length}');
    print('🔧 [DEBUG] isPlayingSingleAlbum = ${widget.isPlayingSingleAlbum}');
    
    for (final task in _tasks) {
      final count = await _taskCompletionService.getTodayTaskSuccesses(task.id);
      completions[task.id] = count;
      print('🔧 [DEBUG] タスク "${task.title}" (ID: ${task.id}) = $count回');
    }
    
    setState(() {
      _todayTaskCompletions = completions;
    });
    
    print('✅ 今日の完了回数読み込み完了: $_todayTaskCompletions');
  } catch (e) {
    print('❌ 今日の完了回数読み込みエラー: $e');
  }
}

  // 【既存メソッドの修正】最後の部分のみ変更
Future<void> _extractColorsFromImage() async {
  if (_isExtractingColors) return;
  
  setState(() {
    _isExtractingColors = true;
  });
  
  try {
    ImageProvider? imageProvider;
    
    if (widget.isPlayingSingleAlbum && widget.albumCoverImage != null) {
      imageProvider = MemoryImage(widget.albumCoverImage!);
    } else if (_imageBytes != null) {
      imageProvider = MemoryImage(_imageBytes!);
    } else if (widget.albumImagePath.isNotEmpty && File(widget.albumImagePath).existsSync()) {
      imageProvider = FileImage(File(widget.albumImagePath));
    }
    
    if (imageProvider != null) {
      final PaletteGenerator paletteGenerator = await PaletteGenerator.fromImageProvider(
        imageProvider,
        size: const Size(200, 200),
        maximumColorCount: 16,
      );
      
      if (mounted) {
        Color selectedColor = const Color(0xFF2D1B69);
        
        double getSaturation(Color color) {
          final r = color.red / 255.0;
          final g = color.green / 255.0;
          final b = color.blue / 255.0;
          
          final max = [r, g, b].reduce((a, b) => a > b ? a : b);
          final min = [r, g, b].reduce((a, b) => a < b ? a : b);
          
          if (max == 0) return 0;
          return (max - min) / max;
        }
        
        double scoreColor(PaletteColor paletteColor) {
          final color = paletteColor.color;
          final population = paletteColor.population;
          final saturation = getSaturation(color);
          final luminance = color.computeLuminance();
          
          double score = 0;
          
          if (population < 100) {
            score -= 500;
          } else if (population < 500) {
            score -= 100;
          } else if (population > 2000) {
            score += 150;
          } else {
            score += 50;
          }
          
          if (saturation > 0.4) {
            score += 300;
          } else if (saturation > 0.25) {
            score += 150;
          } else if (saturation < 0.15) {
            score -= 400;
          }
          
          if (luminance < 0.1) {
            score -= 200;
          } else if (luminance > 0.85) {
            score -= 300;
          } else if (luminance >= 0.2 && luminance <= 0.6) {
            score += 100;
          }
          
          if (saturation > 0.3 && population > 1000) {
            score += 200;
          }
          
          final hue = HSLColor.fromColor(color).hue;
          if ((hue >= 0 && hue <= 30) ||
              (hue >= 180 && hue <= 240) ||
              (hue >= 270 && hue <= 330)) {
            score += 50;
          }
          
          print('🎨 色スコア: $color - sat:${saturation.toStringAsFixed(2)}, lum:${luminance.toStringAsFixed(2)}, pop:$population, hue:${hue.toStringAsFixed(0)}, score:${score.toStringAsFixed(1)}');
          
          return score;
        }
        
        final List<PaletteColor> allColors = [
          if (paletteGenerator.vibrantColor != null) paletteGenerator.vibrantColor!,
          if (paletteGenerator.lightVibrantColor != null) paletteGenerator.lightVibrantColor!,
          if (paletteGenerator.darkVibrantColor != null) paletteGenerator.darkVibrantColor!,
          if (paletteGenerator.mutedColor != null) paletteGenerator.mutedColor!,
          if (paletteGenerator.lightMutedColor != null) paletteGenerator.lightMutedColor!,
          if (paletteGenerator.darkMutedColor != null) paletteGenerator.darkMutedColor!,
          if (paletteGenerator.dominantColor != null) paletteGenerator.dominantColor!,
        ];
        
        if (allColors.isNotEmpty) {
          PaletteColor bestColor = allColors[0];
          double bestScore = scoreColor(bestColor);
          
          for (final paletteColor in allColors) {
            final score = scoreColor(paletteColor);
            if (score > bestScore) {
              bestScore = score;
              bestColor = paletteColor;
            }
          }
          
          selectedColor = bestColor.color;
          // 彩度・明度を鮮やかなレンジに正規化
          // lightness 0.35-0.55: 黒 lerp 0.4 後も色が潰れない明るさを確保
          final rawHsl = HSLColor.fromColor(selectedColor);
          final boostedSat = (rawHsl.saturation * 1.4).clamp(0.50, 0.95);
          final clampedLight = rawHsl.lightness.clamp(0.35, 0.55);
          selectedColor = rawHsl.withSaturation(boostedSat).withLightness(clampedLight).toColor();
          print('🎨 最終選択色（正規化後）: $selectedColor (score: ${bestScore.toStringAsFixed(1)})');
        }
        
        // 【既存メソッドの修正】該当部分のみ
setState(() {
  _dominantColor = selectedColor;
  _accentColor = Colors.black;
  _isExtractingColors = false;
});

// 🔧 修正：非同期で遅延実行
Future.microtask(() {
  if (mounted && widget.onAlbumColorChanged != null) {
    widget.onAlbumColorChanged!(selectedColor);
  }
});

// 🆕 修正：シンプルなコールバック
if (widget.onAlbumColorChanged != null) {
  widget.onAlbumColorChanged!(selectedColor);
}
      }
    } else {
      setState(() {
  _dominantColor = const Color(0xFF2D1B69);
  _accentColor = Colors.black;
  _isExtractingColors = false;
});

Future.microtask(() {
  if (mounted && widget.onAlbumColorChanged != null) {
    widget.onAlbumColorChanged!(const Color(0xFF2D1B69));
  }
});

// 🆕 追加
if (widget.onAlbumColorChanged != null) {
  widget.onAlbumColorChanged!(const Color(0xFF2D1B69));
}
    }
  } catch (e) {
    print('❌ 色抽出エラー: $e');
    setState(() {
  _dominantColor = const Color(0xFF2D1B69);
  _accentColor = Colors.black;
  _isExtractingColors = false;
});

Future.microtask(() {
  if (mounted && widget.onAlbumColorChanged != null) {
    widget.onAlbumColorChanged!(const Color(0xFF2D1B69));
  }
});


// 🆕 追加
if (widget.onAlbumColorChanged != null) {
  widget.onAlbumColorChanged!(const Color(0xFF2D1B69));
}
  }
}

  @override
void dispose() {
  _slideController.dispose();
  _swipeController.dispose();
  _contentScrollController.dispose();
  _progressAnimationController.dispose();
  _triggerProgressController.dispose();
  _audioService.dispose();
  super.dispose();
}


  void _togglePlayPause() {
  if (_isCurrentIdealSelf) return;

  // トリガーページ: カウントダウンを再生/一時停止
  if (_isCurrentTrigger) {
    print('▶️ _togglePlayPause trigger: isAnimating=${_triggerProgressController.isAnimating} value=${_triggerProgressController.value.toStringAsFixed(4)}');
    if (_triggerProgressController.isAnimating) {
      _triggerProgressController.stop();
    } else {
      _triggerProgressController.forward();
    }
    setState(() {});
    return;
  }
  
  // より広範囲の保護
  if (_isForcePageChange) {
    print('🔧 PlayerScreen: 強制ページ変更中のため_togglePlayPause()を無視');
    return;
  }
  
  // バックグラウンド復帰直後の保護（2秒間）
  if (!_isInitializationComplete) {
    print('🔧 PlayerScreen: 初期化未完了のため_togglePlayPause()を無視');
    return;
  }
  
  print('🔧 PlayerScreen: _togglePlayPause() が呼ばれました - 現在の状態: $_isPlaying');
  
  setState(() {
    _isPlaying = !_isPlaying;
  });

  _syncTaskProgressController();

  if (widget.onStateChanged != null) {
    widget.onStateChanged!(
      isPlaying: _isPlaying,
    );
  }

  print('🔧 PlayerScreen: ユーザー操作による再生状態変更: $_isPlaying');
}

  Future<void> _onTaskCompletionTap() async {
    if (_isCurrentIdealSelf || _isCurrentTrigger) return;

    final actualTaskIndex = _currentTaskIdx;
    if (actualTaskIndex < 0 || actualTaskIndex >= _tasks.length) {
      return;
    }
    
    final currentTask = _tasks[actualTaskIndex];
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => CompletionDialog(
        task: currentTask,
        albumName: _idealSelf,
        elapsedSeconds: _elapsedSeconds,
        onYes: () async {
          Navigator.of(context).pop();
          await _recordTaskCompletion(currentTask, true);
          _resetProgressOnly();
        },
        onNo: () async {
          Navigator.of(context).pop();
          await _recordTaskCompletion(currentTask, false);
          _resetProgressOnly();
        },
        onCancel: () {
          Navigator.of(context).pop();
          _resetProgressOnly();
        },
      ),
    );
  }

  // 🔧 修正: 進捗リセット処理（MainWrapperに通知）
  void _resetProgressOnly() {
  _progressAnimationController.stop();
  _progressAnimationController.value = 0.0;

  setState(() {
    _elapsedSeconds = 0;
    _currentProgress = 0.0;
    _isPlaying = false;
  });
  
  if (widget.onStateChanged != null) {
    widget.onStateChanged!(
      isPlaying: false,
      progress: 0.0,
      elapsedSeconds: 0,      
    );
  }
  
  print('🔧 PlayerScreen: 進捗リセットをMainWrapperに通知');
}

  Future<void> _recordTaskCompletion(TaskItem task, bool wasSuccessful) async {
  try {
    // 🔧 デバッグ: 完了記録開始
    print('🔧 [DEBUG] タスク完了記録開始: ${task.title} (ID: ${task.id}), 成功: $wasSuccessful');
    print('🔧 [DEBUG] isPlayingSingleAlbum: ${widget.isPlayingSingleAlbum}');
    print('🔧 [DEBUG] playingSingleAlbumId: ${widget.playingSingleAlbumId}');
    
    if (wasSuccessful) {
      await _audioService.playAchievementSound();
    } else {
      await _audioService.playNotificationSound();
    }

    int oldCount = 0;
    if (wasSuccessful) {
      oldCount = _todayTaskCompletions[task.id] ?? 0;
      setState(() {
        _todayTaskCompletions[task.id] = oldCount + 1;
      });
      print('🔔 即座にカウント更新: ${task.title} ${oldCount} → ${oldCount + 1}');
      
      await _recordNewTaskCompletion();
    }

    if (widget.onTaskCompleted != null) {
      await widget.onTaskCompleted!(task, wasSuccessful);
      
      if (wasSuccessful) {
        widget.onCompletionCountsChanged?.call(_todayTaskCompletions);
        print('🔔 MainWrapperに最新カウントを通知: ${_todayTaskCompletions[task.id]}');
      }
    } else {
      // 🔧 デバッグ: 記録内容を確認
      print('🔧 [DEBUG] recordTaskCompletion呼び出し:');
      print('  - taskId: ${task.id}');
      print('  - taskTitle: ${task.title}');
      print('  - albumType: ${widget.isPlayingSingleAlbum ? 'single' : 'life_dream'}');
      print('  - albumId: ${widget.isPlayingSingleAlbum ? widget.playingSingleAlbumId : null}');
      
      await _taskCompletionService.recordTaskCompletion(
        taskId: task.id,
        taskTitle: task.title,
        wasSuccessful: wasSuccessful,
        elapsedSeconds: _elapsedSeconds,
        albumType: widget.isPlayingSingleAlbum ? 'single' : 'life_dream',
        albumName: _idealSelf,
        albumId: widget.isPlayingSingleAlbum ? widget.playingSingleAlbumId : null,
      );
      
      if (wasSuccessful) {
        widget.onCompletionCountsChanged?.call(_todayTaskCompletions);
      }
      
      // 🔧 追加: 完了記録後にカウントを再読み込み
      await _loadTodayCompletions();
    }
    
    widget.onDataChanged?.call();

  } catch (e) {
    print('❌ タスク完了記録エラー: $e');
    if (wasSuccessful) {
      setState(() {
        _todayTaskCompletions[task.id] = (_todayTaskCompletions[task.id] ?? 1) - 1;
      });
    }
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('❌ Failed to save record'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }
}

// 新規追加メソッド
Future<void> _recordNewTaskCompletion() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final currentCount = prefs.getInt('new_completed_tasks') ?? 0;
    await prefs.setInt('new_completed_tasks', currentCount + 1);
    print('新規完了タスクを記録: ${currentCount + 1}個目');
  } catch (e) {
    print('新規完了タスク記録エラー: $e');
  }
}

  Future<void> _navigateToSettings() async {
    if (widget.onNavigateToSettings != null) {
      widget.onNavigateToSettings!();
    }
  }

  void _navigateToAlbumDetail() {
    if (widget.onNavigateToAlbumDetail != null) {
      widget.onNavigateToAlbumDetail!();
    }
  }

  String _getCurrentTitle() {
  if (_isCurrentIdealSelf) return widget.idealSelf;
  if (_isCurrentTrigger) {
    final idx = _currentTaskIdx;
    if (idx >= 0 && idx < widget.tasks.length) {
      final task = widget.tasks[idx];
      return task.trigger?.name ?? task.title;
    }
    return '';
  }
  // task page
  final idx = _currentTaskIdx;
  return (idx >= 0 && idx < widget.tasks.length)
      ? widget.tasks[idx].title
      : '';
}
  String _getCurrentDescription() {
  if (_isCurrentIdealSelf) {
    return widget.isPlayingSingleAlbum
        ? (widget.tasks.isNotEmpty ? widget.tasks[0].description : '')
        : _todayLyrics;
  }
  if (_isCurrentTrigger) return '';
  final idx = _currentTaskIdx;
  if (idx >= 0 && idx < widget.tasks.length) {
    return widget.tasks[idx].description;
  }
  return '';
  }

  double _getCurrentTimeProgress() {
  if (_isCurrentTrigger) {
    return _triggerProgressController.value.clamp(0.0, 1.0);
  }
  // idealSelf・タスクページ共通: AnimationController.value をそのまま使う
  return _progressAnimationController.value.clamp(0.0, 1.0);
}

String _getCurrentTime() {
  if (_isCurrentIdealSelf) {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }
  if (_isCurrentTrigger) {
    final elapsedSec = (_triggerDurationSeconds * _triggerProgressController.value).round();
    final m = elapsedSec ~/ 60;
    final s = elapsedSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  // タスクページ: animation value から経過秒を導出 → 60fps で更新される
  final idx = _currentTaskIdx;
  if (idx >= 0 && idx < widget.tasks.length) {
    final totalSeconds = widget.tasks[idx].duration * 60;
    final elapsed = (_progressAnimationController.value * totalSeconds).round();
    final minutes = elapsed ~/ 60;
    final seconds = elapsed % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  final elapsedSeconds = widget.initialElapsedSeconds ?? _elapsedSeconds;
  final minutes = elapsedSeconds ~/ 60;
  final seconds = elapsedSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

  String _getTotalTime() {
  if (_isCurrentIdealSelf) return '24:00';
  if (_isCurrentTrigger) return '01:00';
  final idx = _currentTaskIdx;
  if (idx >= 0 && idx < widget.tasks.length) {
    return '${widget.tasks[idx].duration.toString().padLeft(2, '0')}:00';
  }
  return '00:00';
}

  @override
Widget build(BuildContext context) {
  final screenWidth = MediaQuery.of(context).size.width;
  final horizontalPadding = 20.0;
  final albumMargin = 10.0;
  final albumLeftPosition = horizontalPadding + albumMargin;
  final coverSize = screenWidth - 60;
  
  return GestureDetector(
    behavior: HitTestBehavior.translucent,
    onDoubleTap: _onDoubleTap,
    onLongPress: _onLongPress,
    child: NotificationListener<ScrollNotification>(
    onNotification: (notification) {
      if (notification is ScrollUpdateNotification) {
        setState(() {
          _isScrollAtTop = _contentScrollController.position.pixels <= 0;
        });
      }
      return false;
    },
    child: AnimatedContainer(
  duration: const Duration(milliseconds: 800),
  curve: Curves.easeInOut,
  height: MediaQuery.of(context).size.height,
  width: MediaQuery.of(context).size.width,
  decoration: BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: _triggerModeEnabled
          ? () {
              final hsl = HSLColor.fromColor(_dominantColor);
              // 上端だけ微妙に鮮やか・明るく、下端は通常状態と同じ
              final slightlyBrightTop = hsl
                  .withSaturation((hsl.saturation + 0.06).clamp(0.0, 1.0))
                  .withLightness((hsl.lightness + 0.07).clamp(0.0, 1.0))
                  .toColor();
              return [
                slightlyBrightTop,
                Color.lerp(_dominantColor, Colors.black, 0.4)!,
                Color.lerp(_dominantColor, Colors.black, 0.7)!,
              ];
            }()
          : [
              Color.lerp(_dominantColor, Colors.black, 0.4)!,
              Color.lerp(_dominantColor, Colors.black, 0.5)!,
              Color.lerp(_dominantColor, Colors.black, 0.7)!,
            ],
      stops: const [0.0, 0.5, 1.0],
    ),
    borderRadius: const BorderRadius.only(
      topLeft: Radius.circular(16),
      topRight: Radius.circular(16),
    ),
  ),
      child: Column(
        children: [
          SizedBox(height: MediaQuery.of(context).padding.top + 10),
          
          Expanded(
            child: Listener(
              onPointerDown: (event) {
                _shouldPassGestureToParent = false;
              },
              onPointerMove: (event) {
                if (_isScrollAtTop && event.delta.dy > 0 && !_shouldPassGestureToParent) {
                  setState(() {
                    _shouldPassGestureToParent = true;
                  });
                }
              },
              onPointerUp: (event) {
                setState(() {
                  _shouldPassGestureToParent = false;
                });
              },
              onPointerCancel: (event) {
                setState(() {
                  _shouldPassGestureToParent = false;
                });
              },
              child: SingleChildScrollView(
                controller: _contentScrollController,
                physics: _shouldPassGestureToParent 
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                      child: Column(
                        children: [
                          const SizedBox(height: 10),
                          _buildHeader(),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
                    
                    _buildSwipeableAlbumCovers(screenWidth),
                    
                    const SizedBox(height: 20),
                    
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildPageIndicator(),
                          
                          const SizedBox(height: 30),
                          
                          Padding(
                            padding: EdgeInsets.only(left: albumLeftPosition - horizontalPadding),
                            child: _buildSongInfoWithCompletionButton(),
                          ),
                          
                          const SizedBox(height: 30),
                          
                          Center(
                            child: SizedBox(
                              width: coverSize,
                              child: _buildProgressBar(),
                            ),
                          ),
                          
                          const SizedBox(height: 10),
                          
                          _buildControls(),
                          
                          const SizedBox(height: 30),
                          
                          // 🆕 新規追加: Lyric Notesウィジェット
                          if (_shouldShowLyricNotes())
                            Center(
                              child: _buildLyricNotes(coverSize),
                            ),
                          
                          // 🗑️ 削除: _buildCurrentContent() の呼び出しを削除
                          // 🗑️ 削除: _buildAboutArtistSection() の呼び出しを削除
                          
                          SizedBox(height: MediaQuery.of(context).padding.bottom + 30),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
  );
}

  Widget _buildHeader() {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      GestureDetector(
        onTap: widget.onClose ?? () => Navigator.pop(context),
        child: Container(
          padding: const EdgeInsets.all(8),
          child: const Icon(
            Icons.keyboard_arrow_down,
            color: Colors.white,
            size: 28,
          ),
        ),
      ),
      Text(
        _idealSelf, // 🔧 変更：'Uptify' → _idealSelf
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          letterSpacing: -0.5,
          fontFamily: 'SF Pro Text',
        ),
      ),
      GestureDetector(
        onTap: _navigateToSettings,
        child: Container(
          padding: const EdgeInsets.all(8),
          child: const Icon(
            Icons.settings,
            color: Colors.white,
            size: 28,
          ),
        ),
      ),
    ],
  );
}

  Widget _buildSwipeableAlbumCovers(double screenWidth) {
  final scrollHeight = screenWidth - 60;
  final scrollWidth = scrollHeight;
  final coverSize = scrollHeight;
  final itemSpacing = 20.0;

  final totalPages = _pages.length;
  
  
  return Center(
    child: SizedBox(
      width: scrollWidth,
      height: scrollHeight,
      child: GestureDetector(
        onHorizontalDragStart: _handleSwipeStart,
        onHorizontalDragUpdate: _handleSwipeUpdate,
        onHorizontalDragEnd: _handleSwipeEnd,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // 🔧 修正：常に前のジャケットを描画
            if (_currentIndex > 0)
              _buildPositionedJacket(
                index: _currentIndex - 1,
                offset: (_isDragging ? _dragDistance : _swipeAnimation.value) - coverSize - 40,
                coverSize: coverSize,
              ),
            
            // 現在のジャケット
            _buildPositionedJacket(
              index: _currentIndex,
              offset: _isDragging ? _dragDistance : _swipeAnimation.value,
              coverSize: coverSize,
            ),
            
            // 🔧 修正：常に次のジャケットを描画
            if (_currentIndex < totalPages - 1)
              _buildPositionedJacket(
                index: _currentIndex + 1,
                offset: (_isDragging ? _dragDistance : _swipeAnimation.value) + coverSize + 40,
                coverSize: coverSize,
              ),
          ],
        ),
      ),
    ),
  );
}
Widget _buildPositionedJacket({
  required int index,
  required double offset,
  required double coverSize,
}) {
  return Positioned(
    left: offset,
    child: Container(
      width: coverSize,
      height: coverSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        // 🔧 影を削除（boxShadowなし）
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: _buildAlbumCover(index, coverSize),
      ),
    ),
  );
}
Widget _buildAlbumCover(int index, double size) {
  // ページ種別を確認
  if (_pages.isNotEmpty && index < _pages.length &&
      _pages[index].type == _PlayerPageType.trigger) {
    return _buildTriggerAlbumCover(_pages[index].taskIndex, size);
  }

  Widget imageWidget;

  // Reality Remaster写真があるか確認
  RealityRemasterPhoto? remasterPhoto;

  final pageType = _pages.isNotEmpty && index < _pages.length
      ? _pages[index].type
      : (index == 0 && !widget.isPlayingSingleAlbum
          ? _PlayerPageType.idealSelf
          : _PlayerPageType.task);
  final taskIdx = _pages.isNotEmpty && index < _pages.length
      ? _pages[index].taskIndex
      : (widget.isPlayingSingleAlbum ? index : index - 1);

  if (pageType == _PlayerPageType.idealSelf) {
    remasterPhoto = null;
  } else {
    if (taskIdx >= 0 && taskIdx < _tasks.length) {
      final taskId = _tasks[taskIdx].id;
      remasterPhoto = _realityRemasterPhotos[taskId];
    }
  }
  
  // 🆕 追加: Reality Remaster写真があればそれを表示
  if (remasterPhoto != null) {
    imageWidget = Image.memory(
      remasterPhoto.imageBytes,
      width: size,
      height: size,
      fit: BoxFit.cover,
    );
  } else if (widget.isPlayingSingleAlbum) {
    if (widget.albumCoverImage != null) {
      imageWidget = Image.memory(
        widget.albumCoverImage!,
        width: size,
        height: size,
        fit: BoxFit.cover,
      );
    } else {
      imageWidget = _buildDefaultAlbumCover(size, isSingle: true);
    }
  } else {
    if (_imageBytes != null) {
      imageWidget = Image.memory(
        _imageBytes!,
        width: size,
        height: size,
        fit: BoxFit.cover,
      );
    } else if (widget.albumImagePath.isNotEmpty && File(widget.albumImagePath).existsSync()) {
      imageWidget = Image.file(
        File(widget.albumImagePath),
        width: size,
        height: size,
        fit: BoxFit.cover,
      );
    } else {
      imageWidget = _buildDefaultAlbumCover(size, isSingle: false);
    }
  }
  
  return SizedBox(
    width: size,
    height: size,
    child: imageWidget,
  );
}

/// トリガーページ用のアルバムカバー（絵文字 + カウントダウン）
Widget _buildTriggerAlbumCover(int taskIndex, double size) {
  final task = taskIndex >= 0 && taskIndex < widget.tasks.length
      ? widget.tasks[taskIndex]
      : null;
  final trigger = task?.trigger;
  final emoji = trigger?.emoji ?? '⚡';

  final isCurrentPage = _currentPage.type == _PlayerPageType.trigger &&
      _currentPage.taskIndex == taskIndex;

  // 同じ色相を保ちつつ、明るさを確実に明るい帯（L=0.50〜0.68）に固定
  // → 暗い背景（deepPurple×black混合）と常にクッキリ差が出る
  final hsl = HSLColor.fromColor(_dominantColor);
  final sat = (hsl.saturation + 0.15).clamp(0.4, 1.0);
  final centerColor = hsl.withSaturation(sat).withLightness(0.68).toColor();
  final edgeColor   = hsl.withSaturation(sat).withLightness(0.50).toColor();

  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: Alignment.center,
        radius: 0.85,
        colors: [centerColor, edgeColor],
      ),
    ),
    child: Center(
      child: Text(
        emoji,
        style: TextStyle(fontSize: size * 0.45),
      ),
    ),
  );
}

Widget _buildDefaultAlbumCover(double size, {required bool isSingle}) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isSingle
            ? [
                const Color(0xFF8B5CF6),
                const Color(0xFF06B6D4),
              ]
            : [
                const Color(0xFF1DB954),
                const Color(0xFF1ED760),
                const Color(0xFF17A2B8),
              ],
      ),
    ),
    child: Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSingle ? Icons.music_note : Icons.album,
            size: 80,
            color: Colors.white,
          ),
          const SizedBox(height: 16),
          Text(
            isSingle ? 'Album' : 'Ideal Self',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w300,
              fontFamily: 'Hiragino Sans',
            ),
          ),
        ],
      ),
    ),
  );
}

  Widget _buildPageIndicator() {
  final totalPages = _pages.length;
  return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(totalPages, (index) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: _currentIndex == index ? 20 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: _currentIndex == index 
                ? Colors.white 
                : Colors.white.withOpacity(0.3),
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }

  Widget _buildSongInfoWithCompletionButton() {
  final showCompletionButton = !_isCurrentIdealSelf && !_isCurrentTrigger;

  int completionCount = 0;
  TaskItem? currentTask;

  if (showCompletionButton) {
    final actualTaskIndex = _currentTaskIdx;
    if (actualTaskIndex >= 0 && actualTaskIndex < widget.tasks.length) {
      currentTask = widget.tasks[actualTaskIndex];
      completionCount = _todayTaskCompletions[currentTask.id] ?? 0;
    }
  }

  // トリガーページ用：通知時間テキスト
  String? triggerTimeText;
  if (_isCurrentTrigger) {
    final idx = _currentTaskIdx;
    if (idx >= 0 && idx < widget.tasks.length) {
      final t = widget.tasks[idx].trigger?.time;
      if (t != null) {
        final h = t.hour.toString().padLeft(2, '0');
        final m = t.minute.toString().padLeft(2, '0');
        triggerTimeText = '$h:$m';
      }
    }
  }

  // 🆕 追加：完了済みかどうかを判定
  final hasCompleted = completionCount > 0;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Transform.translate(
              offset: const Offset(0, -1),
              child: AutoScrollText(
                text: _getCurrentTitle(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  letterSpacing: -0.8,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Hiragino Sans',
                  height: 1.5,
                ),
                onTap: _navigateToAlbumDetail,
              ),
            ),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: _navigateToAlbumDetail,
              child: Text(
                _artistName,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                  fontSize: 16,
                  fontWeight: FontWeight.w300,
                  fontFamily: 'Hiragino Sans',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      
      if (showCompletionButton) ...[
        const SizedBox(width: 8),
        Column(
          children: [
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _onTaskCompletionTap,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: _triggerModeEnabled
                      ? Color.lerp(_dominantColor, Colors.black, 0.5)!
                      : Color.lerp(_dominantColor, Colors.black, 0.6)!,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: hasCompleted ? const Color(0xFF1DB954) : Colors.white,
                    width: 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: completionCount > 0
                    ? Text(
                        completionCount.toString(),
                        style: const TextStyle(
                          color: Color(0xFF1DB954),
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'SF Pro Rounded',
                        ),
                      )
                    : SizedBox(
                        width: 20,
                        height: 20,
                        child: CustomPaint(
                          painter: ThickPlusPainter(),
                        ),
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(width: 10),
      ],

      // トリガーページ：通知時間を右端に表示（タスク名と同スタイル）
      if (triggerTimeText != null) ...[
        const SizedBox(width: 8),
        Text(
          triggerTimeText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            letterSpacing: -0.8,
            fontWeight: FontWeight.w800,
            fontFamily: 'Hiragino Sans',
            height: 1.5,
          ),
        ),
        const SizedBox(width: 10),
      ],
    ],
  );
}



  // 【既存メソッドの修正】
Widget _buildProgressBar() {
  return Column(
    children: [
      SizedBox(
        height: 4,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: _progressAnimationController,
              builder: (context, child) {
                _debugFrameCount++;
                if (_debugFrameCount % 60 == 0) {
                  print('🖼️ AnimatedBuilder frame#$_debugFrameCount | value=${_progressAnimationController.value.toStringAsFixed(4)} | animating=${_progressAnimationController.isAnimating} | idealSelf=$_isCurrentIdealSelf');
                }
                return SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white.withOpacity(0.3),
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                  trackHeight: 4,
                  trackShape: const RoundedRectSliderTrackShape(),
                  overlayColor: Colors.transparent,
                  padding: EdgeInsets.zero,
                ),
                child: Slider(
                  value: _getCurrentTimeProgress().clamp(0.0, 1.0),
                  onChanged: (value) {},
                ),
              );
              },
            ),
            // 🔧 追加：棒人間のプロットを表示
            if (_isCurrentIdealSelf)
              _buildTaskExecutionPlots(),
          ],
        ),
      ),
      const SizedBox(height: 8),
      AnimatedBuilder(
        animation: _progressAnimationController,
        builder: (context, child) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _getCurrentTime(),
                style: TextStyle(
                  color: Colors.white.withOpacity(0.9),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'SF Pro Text',
                ),
              ),
              Text(
                _getTotalTime(),
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                  fontSize: 12,
                  fontWeight: FontWeight.w300,
                  fontFamily: 'SF Pro Text',
                ),
              ),
            ],
          );
        },
      ),
    ],
  );
}

// 【既存メソッドの修正】
/// 🆕 今日のタスク実行時間をプロット表示（棒人間版）
Widget _buildTaskExecutionPlots() {
  if (!_isCurrentIdealSelf) {
    return const SizedBox.shrink();
  }
  
  return FutureBuilder<List<Map<String, dynamic>>>(
    future: _getTodayTaskExecutions(),
    builder: (context, snapshot) {
      if (!snapshot.hasData || snapshot.data!.isEmpty) {
        return const SizedBox.shrink();
      }
      
      final executions = snapshot.data!;
      final totalMinutesInDay = 24 * 60;
      final screenWidth = MediaQuery.of(context).size.width;
      final coverSize = screenWidth - 60;
      
      return SizedBox(
        width: double.infinity,
        height: 40,
        child: Stack(
          clipBehavior: Clip.none,
          children: executions.asMap().entries.map((entry) {
            final index = entry.key;
            final execution = entry.value;
            final startTime = execution['startTime'] as DateTime;
            final startMinutes = startTime.hour * 60 + startTime.minute;
            final position = startMinutes / totalMinutesInDay;
            
            // 🔧 修正：変数名を変更
            final colorIndex = (index * 7 + startMinutes) % _StickFigurePainter._audienceColors.length;
            final stickFigureColor = _StickFigurePainter._audienceColors[colorIndex];
            
            return Positioned(
              left: position * coverSize - 8,
              bottom: 4,
              child: CustomPaint(
                size: const Size(16, 32),
                painter: _StickFigurePainter(
                  color: stickFigureColor, // 🔧 修正
                ),
              ),
            );
          }).toList(),
        ),
      );
    },
  );
}

// 【新規追加】_buildTaskExecutionPlots() の直後に配置
/// 🆕 今日のタスク実行履歴を取得
Future<List<Map<String, dynamic>>> _getTodayTaskExecutions() async {
  try {
    final today = DateTime.now();
    final todayCompletions = await _dataService.getTaskCompletionsByDate(today);
    
    final executions = <Map<String, dynamic>>[];
    for (final completion in todayCompletions) {
      if (completion.wasSuccessful) {
        executions.add({
          'startTime': completion.startedAt,
          'duration': completion.elapsedSeconds,
        });
      }
    }
    
    return executions;
  } catch (e) {
    print('❌ タスク実行履歴取得エラー: $e');
    return [];
  }
}

 Widget _buildControls() {
  final screenWidth = MediaQuery.of(context).size.width;
  final coverSize = screenWidth - 60;
  
  // 現在のタスクを取得
  TaskItem? currentTask;
  if (!_isCurrentIdealSelf && !_isCurrentTrigger) {
    final actualTaskIndex = _currentTaskIdx;
    if (actualTaskIndex >= 0 && actualTaskIndex < widget.tasks.length) {
      currentTask = widget.tasks[actualTaskIndex];
    }
  }
  
  // アシストボタンが有効かチェック
  final bool isAssistButtonEnabled = currentTask?.assistUrl != null && 
                                     currentTask!.assistUrl!.isNotEmpty;
  
  // 🆕 追加: Reality Remasterボタンが有効かチェック
  final bool isRealityRemasterEnabled = currentTask != null;
  
  // 🆕 追加: 理想に戻すボタンが有効かチェック
  final bool hasRealityRemaster = currentTask != null && 
                                   _realityRemasterPhotos[currentTask.id] != null;
  
  return SizedBox(
    width: screenWidth,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Center(
          child: SizedBox(
            width: coverSize,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 左端: アシストボタン
                _buildAssistButton(
                  isEnabled: isAssistButtonEnabled,
                  onTap: isAssistButtonEnabled
                      ? () => _launchAssistUrl(currentTask!.assistUrl!)
                      : null,
                ),
                
                const Spacer(),
                
                // 🆕 追加: 右端: Reality Remasterボタン or 理想に戻すボタン
                hasRealityRemaster
                    ? _buildResetToIdealButton(onTap: _resetToIdeal)
                    : _buildRealityRemasterButton(
                        isEnabled: isRealityRemasterEnabled,
                        onTap: isRealityRemasterEnabled ? _openRealityRemasterCamera : null,
                      ),
              ],
            ),
          ),
        ),
        
        // 中央: 再生ボタンとその左右のスキップ・戻るボタン
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 戻るボタン
            _buildControlButton(
              icon: Icons.skip_previous_rounded,
              onTap: () {
                if (_currentIndex > 0) {
                  _stopTriggerCountdown();
                  _animateToPage(_currentIndex - 1);
                }
              },
              size: 40,
              color: Colors.white,
            ),

            const SizedBox(width: 24),

            // 再生ボタン
            GestureDetector(
              onTap: _togglePlayPause,
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  _getPlayPauseIcon(),
                  color: Color.lerp(_dominantColor, Colors.black, 0.6)!,
                  size: 45,
                ),
              ),
            ),
            
            const SizedBox(width: 24),
            
            // スキップボタン
            _buildControlButton(
              icon: Icons.skip_next_rounded,
              onTap: () {
                final maxIndex = _pages.length - 1;
                if (_currentIndex < maxIndex) {
                  _stopTriggerCountdown();
                  _animateToPage(_currentIndex + 1);
                }
              },
              size: 40,
              color: Colors.white,
            ),
          ],
        ),
      ],
    ),
  );
}

// 🔧 修正版: アシストURLを起動
  Future<void> _launchAssistUrl(String url) async {
    try {
      // 🆕 URLの正規化（https:// を自動追加）
      String normalizedUrl = url.trim();
      
      // プロトコルがない場合は https:// を追加
      if (!normalizedUrl.startsWith('http://') && 
          !normalizedUrl.startsWith('https://')) {
        normalizedUrl = 'https://$normalizedUrl';
      }
      
      print('🔗 URL起動試行: $normalizedUrl (元: $url)');
      
      final Uri uri = Uri.parse(normalizedUrl);
      
      // URLが起動可能かチェック
      if (await canLaunchUrl(uri)) {
        await launchUrl(
          uri,
          mode: LaunchMode.externalApplication, // 外部ブラウザ/アプリで開く
        );
        print('✅ アシストURL起動成功: $normalizedUrl');
      } else {
        // 起動できない場合のエラー処理
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.error_outline, color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Could not open URL: $normalizedUrl',
                      style: const TextStyle(fontFamily: 'Hiragino Sans'),
                    ),
                  ),
                ],
              ),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        print('❌ URL起動失敗: $normalizedUrl');
      }
    } catch (e) {
      print('❌ URL起動エラー: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Error occurred while opening URL',
                    style: TextStyle(fontFamily: 'Hiragino Sans'),
                  ),
                ),
              ],
            ),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    }
  }

  // 🆕 新規メソッド: アシストボタンの構築
  Widget _buildAssistButton({
    required bool isEnabled,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: isEnabled ? onTap : null,
      child: Icon(
        Icons.open_in_new,
        color: isEnabled 
            ? Colors.white 
            : Colors.white.withOpacity(0.3),
        size: 26,
      ),
    );
  }

  Widget _buildControlButton({
  required IconData icon,
  required VoidCallback onTap,
  required double size,
  Color? color, // 🔧 追加：色指定
}) {
  return GestureDetector(
    onTap: onTap,
    child: Icon(
      icon,
      color: color ?? Colors.white.withOpacity(0.7), // 🔧 デフォルトは半透明白
      size: size,
    ),
  );
}

// 🆕 Reality Remasterボタン
  Widget _buildRealityRemasterButton({
    required bool isEnabled,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: isEnabled ? onTap : null,
      child: Icon(
        Icons.camera_alt,
        color: isEnabled 
            ? Colors.white 
            : Colors.white.withOpacity(0.3),
        size: 26,
      ),
    );
  }
  
  // 🆕 理想に戻すボタン
  Widget _buildResetToIdealButton({
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: const Icon(
        Icons.refresh,
        color: Color(0xFF1DB954),
        size: 26,
      ),
    );
  }

  

  // 🆕 新規追加メソッド1: Lyric Notesを表示すべきか判定
bool _shouldShowLyricNotes() {
  if (_isCurrentIdealSelf || _isCurrentTrigger) return false;
  
  // タスクが存在するか確認
  final task = _getCurrentTask();
  return task != null;
}


/// 現在のタスクを取得（Lyric Note付き）
TaskItem? _getCurrentTask() {
  TaskItem? task;
  final idx = _currentTaskIdx;
  if (idx >= 0 && idx < widget.tasks.length) {
    task = widget.tasks[idx];
  }
  
  if (task == null) return null;
  
  // Lyric Notesを反映
  if (_taskLyricNotes.containsKey(task.id)) {
    final notesFromMap = _taskLyricNotes[task.id]!;
    print('📝 タスク "${task.title}" のメモ取得: ${notesFromMap.length}行 (taskId: ${task.id})');
    return task.copyWith(lyricNotes: notesFromMap);
  }
  
  print('📝 タスク "${task.title}" のメモなし (taskId: ${task.id})');
  return task;
}


Widget _buildLyricNotes(double coverSize) {
  final task = _getCurrentTask();
  if (task == null) {
    return const SizedBox.shrink();
  }
  
  print('🎨 LyricNotesWidget構築: タスク="${task.title}", ID=${task.id}, メモ数=${task.lyricNotes?.length ?? 0}'); // 🔧 追加
  
  // トリガーモード時: lyrics は通常からほぼ変えず、埋もれない程度に微調整
  final lyricAlbumColor = _triggerModeEnabled
      ? () {
          final hsl = HSLColor.fromColor(_dominantColor);
          return hsl
              .withSaturation((hsl.saturation + 0.04).clamp(0.0, 1.0))
              .withLightness((hsl.lightness + 0.05).clamp(0.0, 1.0))
              .toColor();
        }()
      : _dominantColor;

  return LyricNotesWidget(
    task: task,
    albumWidth: coverSize,
    albumColor: lyricAlbumColor,
    albumId: widget.playingSingleAlbumId,
    isSingleAlbum: widget.isPlayingSingleAlbum,
    onNoteSaved: (taskId, notes) async {
      print('💾 onNoteSaved呼び出し: taskId=$taskId, notes=${notes.length}行'); // 🔧 追加
      
      // 🔧 修正: まずローカル変数を更新
      setState(() {
        _taskLyricNotes[taskId] = notes;
        
        // 🆕 追加: _tasksリストも更新
        final taskIndex = _tasks.indexWhere((t) => t.id == taskId);
        if (taskIndex != -1) {
          _tasks[taskIndex] = _tasks[taskIndex].copyWith(lyricNotes: notes);
          print('✅ _tasksリスト更新: index=$taskIndex, notes=${notes.length}行'); // 🔧 追加
        }
      });
      
      print('✅ PlayerScreen: Lyric Notes更新完了 (${notes.length}行)');
    },
  );
}

/// 🔧 修正：再生/一時停止アイコンを取得
IconData _getPlayPauseIcon() {
  if (_isCurrentIdealSelf) {
    return Icons.pause_rounded;
  }
  if (_isCurrentTrigger) {
    return _triggerProgressController.isAnimating
        ? Icons.pause_rounded
        : Icons.play_arrow_rounded;
  }
  
  // シングルアルバムの場合：_isPlayingの値で判定
  if (widget.isPlayingSingleAlbum) {
    return _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded;  // 🔧 変更：適度な丸み
  }
  
  // ライフドリームアルバムのタスク（index≥1）：_isPlayingの値で判定
  return _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded;  // 🔧 変更：適度な丸み
}
}
// 🆕 完全修正：自動スクロールテキストウィジェット
class AutoScrollText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final VoidCallback? onTap;
  
  const AutoScrollText({
    super.key,
    required this.text,
    required this.style,
    this.onTap,
  });

  @override
  State<AutoScrollText> createState() => _AutoScrollTextState();
}

// 【既存クラスの修正】ファイル末尾
/// 🆕 棒人間を描画するカスタムペインター（audience_grid.dartと同じ形状）
class _StickFigurePainter extends CustomPainter {
  final Color color;
  
  // 🔧 追加：audience_grid.dartと同じ色リスト
  static const List<Color> _audienceColors = [
    // 落ち着いた暖色系
    Color(0xFFEF5350), // ソフトレッド
    Color(0xFFFF7043), // ソフトオレンジ
    Color(0xFFFFCA28), // ソフトイエロー
    Color(0xFFEC407A), // ソフトピンク
    Color(0xFFFFB74D), // ソフトアンバー
    
    // 落ち着いた寒色系
    Color(0xFF42A5F5), // ソフトブルー
    Color(0xFF5C6BC0), // ソフトインディゴ
    Color(0xFF7E57C2), // ソフトパープル
    Color(0xFFAB47BC), // ソフトマゼンタ
    Color(0xFF26C6DA), // ソフトシアン
    
    // 落ち着いた緑系
    Color(0xFF66BB6A), // ソフトグリーン
    Color(0xFF26A69A), // ソフトティール
    Color(0xFF9CCC65), // ソフトライム
    Color(0xFF78909C), // ブルーグレー
    
    // 中間トーン
    Color(0xFFEF5350), // コーラル
    Color(0xFFF06292), // ローズ
    Color(0xFFBA68C8), // ラベンダー
    Color(0xFF9575CD), // ライトパープル
    Color(0xFF64B5F6), // スカイブルー
    Color(0xFF4DD0E1), // アクア
    Color(0xFF4DB6AC), // ターコイズ
    Color(0xFF81C784), // ミントグリーン
    
    // 明るめのニュートラル
    Color(0xFFFFB74D), // ピーチ
    Color(0xFFFFD54F), // サンシャイン
    Color(0xFFDCE775), // ライム
    Color(0xFFAED581), // リーフグリーン
    Color(0xFFA1887F), // ブラウン
    Color(0xFF90A4AE), // グレイブルー
    
    // 明るい色（控えめ）
    Color(0xFFFFFFFF), // 白
    Color(0xFFF5F5F5), // オフホワイト
    Color(0xFFEEEEEE), // ライトグレー
    Color(0xFFE0E0E0), // シルバー
  ];
  
  _StickFigurePainter({required this.color});
  
  @override
  void paint(Canvas canvas, Size size) {
    final audienceSize = 14.0;
    
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, audienceSize * 0.15)
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final scale = (audienceSize * 1.5) / 20;
    
    // 頭（塗りつぶし）
    final headRadius = 3 * scale;
    canvas.drawCircle(
      Offset(centerX, centerY - 5 * scale),
      headRadius,
      fillPaint,
    );
    
    // 体
    canvas.drawLine(
      Offset(centerX, centerY - 3 * scale),
      Offset(centerX, centerY + 4 * scale),
      paint,
    );
    
    // 左腕
    canvas.drawLine(
      Offset(centerX, centerY - 1 * scale),
      Offset(centerX - 2.5 * scale, centerY + 1.5 * scale),
      paint,
    );
    
    // 右腕
    canvas.drawLine(
      Offset(centerX, centerY - 1 * scale),
      Offset(centerX + 2.5 * scale, centerY + 1.5 * scale),
      paint,
    );
    
    // 左脚
    canvas.drawLine(
      Offset(centerX, centerY + 4 * scale),
      Offset(centerX - 2 * scale, centerY + 8 * scale),
      paint,
    );
    
    // 右脚
    canvas.drawLine(
      Offset(centerX, centerY + 4 * scale),
      Offset(centerX + 2 * scale, centerY + 8 * scale),
      paint,
    );
  }
  
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AutoScrollTextState extends State<AutoScrollText> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _isOverflowing = false;
  double _textWidth = 0;
  double _containerWidth = 0; // 🆕 追加

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 10),
      vsync: this,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _calculateTextWidth();
    });
  }

  @override
  void didUpdateWidget(AutoScrollText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.reset();
      setState(() {
        _isOverflowing = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _calculateTextWidth();
      });
    }
  }

  
  

  void _calculateTextWidth() {
    final textPainter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    setState(() {
      _textWidth = textPainter.width;
    });
  }

  void _checkOverflow(double containerWidth) {
    _containerWidth = containerWidth; // 🆕 保存
    final shouldOverflow = _textWidth > containerWidth;

    if (shouldOverflow != _isOverflowing) {
      setState(() {
        _isOverflowing = shouldOverflow;
      });

      if (_isOverflowing) {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) {
            _controller.repeat();
          }
        });
      } else {
        _controller.stop();
        _controller.reset();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _checkOverflow(constraints.maxWidth);
          });

          return SizedBox(
            width: constraints.maxWidth,
            height: widget.style.fontSize != null 
                ? widget.style.fontSize! * 1.5
                : 26.4,
            child: _isOverflowing
                ? ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      maxWidth: double.infinity,
                      child: AnimatedBuilder(
                        animation: _controller,
                        builder: (context, child) {
                          final offset = _controller.value * (_textWidth + 40);
                          return Transform.translate(
                            offset: Offset(-offset, 0),
                            child: SizedBox(
                              width: _textWidth * 2 + 40, // 🔧 修正：明示的に幅を指定
                              child: Row(
                                mainAxisSize: MainAxisSize.min, // 🔧 追加
                                children: [
                                  SizedBox(
                                    width: _textWidth,
                                    child: Text(
                                      widget.text,
                                      style: widget.style,
                                      maxLines: 1,
                                      overflow: TextOverflow.visible,
                                    ),
                                  ),
                                  const SizedBox(width: 40),
                                  SizedBox(
                                    width: _textWidth,
                                    child: Text(
                                      widget.text,
                                      style: widget.style,
                                      maxLines: 1,
                                      overflow: TextOverflow.visible,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.text,
                      style: widget.style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          );
        },
      ),
    );
  }
}