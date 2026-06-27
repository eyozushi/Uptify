// settings_screen.dart - trigger機能対応版
import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import '../models/task_item.dart';
import '../models/single_album.dart';
import '../services/data_service.dart';
import '../services/notification_service.dart';
import 'package:flutter/services.dart';
import 'package:palette_generator/palette_generator.dart';

class SettingsScreen extends StatefulWidget {
  final String idealSelf;
  final String artistName;
  final String todayLyrics;
  final File? albumImage;
  final Uint8List? albumCoverImage;
  final List<TaskItem> tasks;
  final bool isEditingLifeDream;
  final String? albumId;  // 🆕 追加：削除用のアルバムID
  final VoidCallback? onClose;
  final Function(Map<String, dynamic>)? onSave;
  final VoidCallback? onDelete;  // 🆕 追加：削除コールバック

  const SettingsScreen({
    super.key,
    required this.idealSelf,
    required this.artistName,
    required this.todayLyrics,
    this.albumImage,
    this.albumCoverImage,
    required this.tasks,
    this.isEditingLifeDream = true,
    this.albumId,  // 🆕 追加
    this.onClose,
    this.onSave,
    this.onDelete,  // 🆕 追加
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}


class _SettingsScreenState extends State<SettingsScreen> {
  final DataService _dataService = DataService();
  final NotificationService _notificationService = NotificationService();

  // 背景色用のフィールド
  Color _dominantColor = Colors.black;
Color _accentColor = Colors.black;
  bool _isExtractingColors = false;

  late TextEditingController _idealSelfController;

  List<TaskItem> _tasks = [];
  List<TextEditingController> _taskTitleControllers = [];
  List<TextEditingController> _taskUrlControllers = [];
  List<TriggerItem?> _taskTriggers = [];
  bool _isLoading = false;

  // トリガープリセット
  static const _triggerPresets = [
    ('Wake Up', '☀️'),
    ('Brush Teeth (Morning)', '🪥'),
    ('Breakfast', '🍳'),
    ('Leave for Work', '🚶'),
    ('Arrive at Work', '🏢'),
    ('Lunch', '🍱'),
    ('Get Home', '🏠'),
    ('Dinner', '🍽️'),
    ('Shower', '🚿'),
    ('Brush Teeth (Night)', '🦷'),
    ('Custom', '✏️'),
  ];
  
  // 画像関連の変数
  File? _albumImage;
  Uint8List? _imageBytes;
  bool _hasImageChanged = false;

  @override
void initState() {
  super.initState();
  
  _idealSelfController = TextEditingController(text: widget.idealSelf);
  // 🗑️ 削除：_artistNameController、_todayLyricsController
  
  _albumImage = widget.albumImage;
  _imageBytes = widget.albumCoverImage;
  
  _initializeTasks();

  for (int i = 0; i < _tasks.length; i++) {
    _taskTitleControllers.add(TextEditingController(text: _tasks[i].title));
    _taskUrlControllers.add(TextEditingController(text: _tasks[i].assistUrl ?? ''));
    _taskTriggers.add(_tasks[i].trigger);
  }
  
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _extractColorsFromImage();
  });
}

  void _initializeTasks() {
  _tasks.clear();
  
  // シングルアルバムの場合は既存タスクをそのまま使用（IDとLyric Noteを保持）
  if (!widget.isEditingLifeDream) {
    for (int i = 0; i < widget.tasks.length; i++) {
      final task = widget.tasks[i];
      _tasks.add(TaskItem(
        id: task.id, // 🔧 追加：既存のIDを保持
        title: task.title,
        description: task.description,
        color: const Color(0xFF1DB954),
        duration: task.duration,
        assistUrl: task.assistUrl,
        lyricNotes: task.lyricNotes, // 🔧 追加：既存のLyric Noteを保持
        trigger: task.trigger,
      ));
    }
  } else {
    // ライフドリームアルバムは4つ固定（IDとLyric Noteを保持）
    for (int i = 0; i < widget.tasks.length && i < 4; i++) {
      final task = widget.tasks[i];
      _tasks.add(TaskItem(
        id: task.id, // 🔧 追加：既存のIDを保持
        title: task.title,
        description: task.description,
        color: const Color(0xFF1DB954),
        duration: task.duration,
        assistUrl: task.assistUrl,
        lyricNotes: task.lyricNotes, // 🔧 追加：既存のLyric Noteを保持
        trigger: task.trigger,
      ));
    }

    final defaultTasks = _dataService.getDefaultTasks();
    for (int i = _tasks.length; i < 4; i++) {
      final defaultTask = defaultTasks[i];
      _tasks.add(TaskItem(
        id: defaultTask.id, // 🔧 追加：デフォルトタスクのIDを使用
        title: defaultTask.title,
        description: defaultTask.description,
        color: const Color(0xFF1DB954),
        duration: defaultTask.duration,
        assistUrl: defaultTask.assistUrl,
        lyricNotes: defaultTask.lyricNotes, // 🔧 追加：デフォルトのLyric Note
      ));
    }
  }
}
  @override
void dispose() {
  _idealSelfController.dispose();
  // 🗑️ 削除：_artistNameController、_todayLyricsController
  
  for (var controller in _taskTitleControllers) {
    controller.dispose();
  }
  // 🗑️ 削除：_taskDescriptionControllers
  for (var controller in _taskUrlControllers) {
    controller.dispose();
  }
  
  super.dispose();
}

  Future<void> _selectImageFromGallery() async {
    try {
      final ImagePicker picker = ImagePicker();
      
      final source = await _showImageSourceDialog();
      if (source == null) return;
      
      final XFile? image = await picker.pickImage(
        source: source,
        maxWidth: 1000,
        maxHeight: 1000,
        imageQuality: 85,
      );
      
      if (image != null) {
        final bytes = await image.readAsBytes();
        setState(() {
          _imageBytes = bytes;
          _albumImage = null;
          _hasImageChanged = true;
        });
        _showMessage('Photo selected', isSuccess: true);
      } else {
        _showMessage('Photo selection cancelled', isSuccess: false);
      }
    } catch (e) {
      _showMessage('Failed to select photo: $e', isSuccess: false);
    }
  }

  Future<ImageSource?> _showImageSourceDialog() async {
    return await showDialog<ImageSource>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1A2E),
          title: const Text(
            'Select Photo',
            style: TextStyle(color: Colors.white, fontFamily: 'Hiragino Sans'),
          ),
          content: const Text(
            'Choose how to get photo',
            style: TextStyle(color: Colors.white70, fontFamily: 'Hiragino Sans'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(ImageSource.camera),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.camera_alt, color: Color(0xFF1DB954), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Camera',
                    style: TextStyle(color: Color(0xFF1DB954)),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(ImageSource.gallery),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.photo_library, color: Color(0xFF1DB954), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Gallery',
                    style: TextStyle(color: Color(0xFF1DB954)),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _removeImage() {
    setState(() {
      _albumImage = null;
      _imageBytes = null;
      _hasImageChanged = true;
    });
    _showMessage('Image deleted', isSuccess: true);
  }

  void _showMessage(String message, {required bool isSuccess}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isSuccess ? Icons.check_circle : Icons.error_outline,
              color: Colors.white,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontFamily: 'Hiragino Sans'),
              ),
            ),
          ],
        ),
        backgroundColor: isSuccess ? const Color(0xFF1DB954) : Colors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  // 全アルバムを横断してトリガー時間の重複をチェック
  // 重複があればエラーメッセージを返す。なければnull
  Future<String?> _checkTriggerTimeConflicts() async {
    // 現在編集中のタスクのトリガー時間をマップに収集（taskId → time文字列）
    final Map<String, String> timeToLabel = {}; // "H:MM" → "タスク名"

    for (int i = 0; i < _tasks.length; i++) {
      final trigger = _taskTriggers.length > i ? _taskTriggers[i] : null;
      if (trigger == null) continue;
      final key = '${trigger.time.hour}:${trigger.time.minute}';
      if (timeToLabel.containsKey(key)) {
        return 'Trigger time conflict (${trigger.time.hour}:${trigger.time.minute.toString().padLeft(2, '0')}): same time already in use';
      }
      timeToLabel[key] = _taskTitleControllers[i].text;
    }

    // 他のアルバムのトリガーと照合
    try {
      final currentAlbumId = widget.isEditingLifeDream ? null : widget.albumId;

      // 他のシングルアルバム
      final allSingleAlbums = await _dataService.loadSingleAlbums();
      for (final album in allSingleAlbums) {
        if (album.id == currentAlbumId) continue; // 編集中は除く
        for (final task in album.tasks) {
          if (task.trigger == null) continue;
          final t = task.trigger!;
          final key = '${t.time.hour}:${t.time.minute}';
          if (timeToLabel.containsKey(key)) {
            return 'Trigger time conflict (${t.time.hour}:${t.time.minute.toString().padLeft(2, '0')}): ${timeToLabel[key]} and ${album.albumName} / ${task.title}';
          }
        }
      }

      // ドリームアルバムのタスク（編集中でなければ照合）
      if (!widget.isEditingLifeDream) {
        final userData = await _dataService.loadUserData();
        final dreamTasks = userData['tasks'];
        if (dreamTasks is List) {
          for (final taskJson in dreamTasks) {
            final task = taskJson is TaskItem ? taskJson : TaskItem.fromJson(taskJson as Map<String, dynamic>);
            if (task.trigger == null) continue;
            final t = task.trigger!;
            final key = '${t.time.hour}:${t.time.minute}';
            if (timeToLabel.containsKey(key)) {
              return 'Trigger time conflict (${t.time.hour}:${t.time.minute.toString().padLeft(2, '0')}): ${timeToLabel[key]} and Dream Album / ${task.title}';
            }
          }
        }
      }
    } catch (e) {
      // チェック失敗時は通過させる
    }

    return null;
  }

  Future<void> _saveSettings() async {
  setState(() {
    _isLoading = true;
  });

  try {
    // タスクデータを更新
    for (int i = 0; i < _tasks.length; i++) {
      final newTrigger = i < _taskTriggers.length ? _taskTriggers[i] : null;
      _tasks[i] = TaskItem(
        id: _tasks[i].id,
        title: _taskTitleControllers[i].text.trim().isEmpty
            ? 'Task ${i + 1}'
            : _taskTitleControllers[i].text,
        description: '',
        color: const Color(0xFF1DB954),
        duration: _tasks[i].duration,
        assistUrl: _taskUrlControllers[i].text.trim().isEmpty
            ? null
            : _taskUrlControllers[i].text.trim(),
        lyricNotes: _tasks[i].lyricNotes,
        trigger: newTrigger,
      );
    }

    // 同じ時間のトリガー重複チェック
    final conflictMsg = await _checkTriggerTimeConflicts();
    if (conflictMsg != null) {
      setState(() { _isLoading = false; });
      if (mounted) _showMessage(conflictMsg, isSuccess: false);
      return;
    }

    // トリガー通知をスケジュール
    final scheduleAlbumId = widget.isEditingLifeDream ? null : widget.albumId;
    for (int i = 0; i < _tasks.length; i++) {
      final trigger = _tasks[i].trigger;
      if (trigger != null) {
        await _notificationService.scheduleTriggerNotification(
          taskId: _tasks[i].id,
          taskTitle: _tasks[i].title,
          triggerName: trigger.name,
          emoji: trigger.emoji,
          time: trigger.time,
          taskIndex: i,
          albumId: scheduleAlbumId,
        );
      } else {
        await _notificationService.cancelTriggerNotification(_tasks[i].id);
      }
    }

    // 🔧 修正：シングルアルバムとドリームアルバムで保存先を分岐
    if (!widget.isEditingLifeDream && widget.albumId != null) {
      // シングルアルバムの場合
      final updatedAlbum = SingleAlbum(
        id: widget.albumId!,
        albumName: _idealSelfController.text,
        albumCoverImage: _hasImageChanged ? _imageBytes : widget.albumCoverImage,
        tasks: _tasks,
        createdAt: DateTime.now(),
      );
      
      await _dataService.saveSingleAlbum(updatedAlbum);
      
      if (mounted) {
        _showMessage('"${updatedAlbum.albumName}" has been updated', isSuccess: true);
        
        // 🔧 修正：保存前に色を抽出
  await _extractColorsFromImage();

        final result = {
          'idealSelf': _idealSelfController.text,
          'artistName': widget.artistName,
          'todayLyrics': widget.todayLyrics,
          'tasks': _tasks,
          'albumImage': null,
          'imageBytes': _imageBytes,
          'hasImageChanged': _hasImageChanged,
          'backgroundColor': _dominantColor,
        };
        
        if (widget.onSave != null) {
          widget.onSave!(result);
        } else {
          Navigator.pop(context, result);
        }
      }
    } else {
      // ドリームアルバムの場合（既存の処理）
      final data = {
        'idealSelf': _idealSelfController.text,
        'artistName': widget.artistName,
        'todayLyrics': widget.todayLyrics,
        'tasks': _tasks.map((task) => task.toJson()).toList(),
        'imageBytes': _imageBytes,
      };

      await _dataService.saveUserData(data);
      
      // ドリームアルバムの場合
if (mounted) {
  _showMessage('Settings saved', isSuccess: true);
  
  // 🔧 修正：保存前に色を抽出
  await _extractColorsFromImage();
  
  final result = {
    'idealSelf': _idealSelfController.text,
    'artistName': widget.artistName,
    'todayLyrics': widget.todayLyrics,
    'tasks': _tasks,
    'albumImage': _albumImage,
    'imageBytes': _imageBytes,
    'hasImageChanged': _hasImageChanged,
    'backgroundColor': _dominantColor, // 🆕 追加：抽出色を渡す
  };
  
  if (widget.onSave != null) {
    widget.onSave!(result);
  } else {
    Navigator.pop(context, result);
  }
}
    }
  } catch (e) {
    if (mounted) {
      _showMessage('Failed to save', isSuccess: false);
    }
    print('❌ 設定保存エラー: $e');
  } finally {
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }
}

  @override
Widget build(BuildContext context) {
  return Scaffold( // 🆕 追加
    resizeToAvoidBottomInset: true, // 🆕 追加：キーボードに応じてリサイズ
    body: Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(_dominantColor, Colors.black, 0.3)!,
            Color.lerp(_dominantColor, Colors.black, 0.3)!,
          ],
          stops: const [0.0, 1.0],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top,
        ),
        child: Column(
          children: [
            _buildHeader(),
            
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom + 20, // 🔧 修正：+20を追加
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 10),
                      
                      _buildImageSection(),
                      
                      const SizedBox(height: 32),
                      
                      _buildAlbumInfoSection(),
                      
                      const SizedBox(height: 40),
                      
                      _buildTasksSection(),
                      
                      const SizedBox(height: 32),
                      
                      if (!widget.isEditingLifeDream) _buildDeleteSection(),
                      
                      const SizedBox(height: 20),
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
  return Padding(
    padding: const EdgeInsets.all(20),
    child: SizedBox(
      height: 44,  // 🔧 追加：十分な高さを確保
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 中央のタイトル
          const Center(
            child: Text(
              'Album Settings',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
            letterSpacing: -0.2,
                fontWeight: FontWeight.w600,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ),
          
          // 左側の戻るボタン
          Positioned(
            left: 0,
            top: 0,  // 🔧 追加
            bottom: 0,  // 🔧 追加
            child: GestureDetector(
              onTap: widget.onClose ?? () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                alignment: Alignment.center,  // 🔧 追加
                child: const Icon(
                  Icons.chevron_left,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
          ),
          
          // 右側の保存ボタン
          Positioned(
            right: 0,
            top: 0,  // 🔧 追加
            bottom: 0,  // 🔧 追加
            child: GestureDetector(
              onTap: _isLoading ? null : _saveSettings,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                alignment: Alignment.center,  // 🔧 追加
                decoration: BoxDecoration(
                  color: _isLoading 
                      ? Colors.white.withOpacity(0.1)
                      : const Color(0xFF1DB954),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: _isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Text(
                        'Save',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          fontFamily: 'Hiragino Sans',
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
  

  Widget _buildImageSection() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 🔧 修正：セクションヘッダー（統一スタイル）
      Row(
        children: [
          Container(
            width: 4,
            height: 20,
            decoration: BoxDecoration(
              color: _dominantColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            widget.isEditingLifeDream ? 'Ideal Self Image' : 'Album Cover',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
            letterSpacing: -0.2,
              fontWeight: FontWeight.w600,
              fontFamily: 'Hiragino Sans',
            ),
          ),
        ],
      ),
      
      const SizedBox(height: 20),
      
      // 画像プレビュー
      Center(
        child: Container(
          width: 200,
          height: 200,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: _buildImagePreview(),
          ),
        ),
      ),
      
      const SizedBox(height: 20),
      
      // 🔧 修正：写真選択ボタンのみ（削除ボタンと説明文を削除）
      Center(
        child: _buildImageButton(
          onTap: _selectImageFromGallery,
          icon: Icons.photo_library,
          label: 'Select Photo',
          color: _dominantColor,
        ),
      ),
      

    ],
  );
}

  Widget _buildImagePreview() {
    if (_imageBytes != null) {
      return Image.memory(
        _imageBytes!,
        width: 200,
        height: 200,
        fit: BoxFit.cover,
      );
    } else if (_albumImage != null) {
      return Image.file(
        _albumImage!,
        width: 200,
        height: 200,
        fit: BoxFit.cover,
      );
    } else {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1DB954),
              Color(0xFF1ED760),
              Color(0xFF17A2B8),
            ],
          ),
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.image_outlined,
                size: 48,
                color: Colors.white,
              ),
              SizedBox(height: 12),
              Text(
                'No Image',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontFamily: 'Hiragino Sans',
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  Widget _buildImageButton({
    required VoidCallback onTap,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTasksSection() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // セクションヘッダー
      Row(
        children: [
          Container(
            width: 4,
            height: 20,
            decoration: BoxDecoration(
              color: _dominantColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Task Settings',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              letterSpacing: -0.2,
              fontWeight: FontWeight.w600,
              fontFamily: 'Hiragino Sans',
            ),
          ),
        ],
      ),
      
      const SizedBox(height: 24),
      
      ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _tasks.length,
        onReorder: _onReorderTasks,
        itemBuilder: (context, index) {
          return _buildTaskEditor(index);
        },
      ),
      
      if (!widget.isEditingLifeDream) ...[
        const SizedBox(height: 24),
        
        Center(
          child: GestureDetector(
            onTap: _addNewTask,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF1DB954),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.add,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Add Task',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Hiragino Sans',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ],
  );
}
  Widget _buildTaskEditor(int index) {
  return Container(
    key: ValueKey(_tasks[index].id),
    margin: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 🔧 修正：タスクヘッダー（シンプル化）
        Row(
          children: [
            // ドラッグハンドル
            Icon(
              Icons.drag_indicator,
              color: Colors.white.withOpacity(0.5),
              size: 24,
            ),
            const SizedBox(width: 12),
            
            // 🔧 修正：タスク番号削除、タイトルを緑色に
            Expanded(
              child: Text(
                'Task ${index + 1}',
                style: const TextStyle(
                  color: Color(0xFF1DB954),  // 🔧 修正：緑色
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Hiragino Sans',
                ),
              ),
            ),
            
            // シングルアルバムの場合のみ削除ボタン
            if (!widget.isEditingLifeDream && _tasks.length > 1)
              GestureDetector(
                onTap: () => _removeTask(index),
                child: Icon(
                  Icons.remove_circle_outline,
                  color: Colors.red.withOpacity(0.7),
                  size: 24,
                ),
              ),
          ],
        ),
        
        const SizedBox(height: 16),
        
        // 🔧 修正：タイトル（統一スタイル）
        _buildSimpleTaskField(
          label: 'Title',
          controller: _taskTitleControllers[index],
          hint: 'Enter task title',
        ),
        
        const SizedBox(height: 16),
        
        // 🔧 修正：URL（統一スタイル）
        _buildSimpleTaskUrlField(
          label: 'URL',
          controller: _taskUrlControllers[index],
          hint: 'https://example.com',
          taskIndex: index,
        ),
        
        const SizedBox(height: 16),
        
        // 🔧 修正：再生時間（統一スタイル）
        _buildSimpleTimeSelection(index),
        
        const SizedBox(height: 16),

        // トリガー設定
        _buildTriggerSection(index),

        // 区切り線
        if (index < _tasks.length - 1)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Divider(
              color: Colors.white.withOpacity(0.1),
              thickness: 1,
            ),
          ),
      ],
    ),
  );
}

// 🆕 新規追加メソッド：シンプルなタスクフィールド（統一スタイル）
Widget _buildSimpleTaskField({
  required String label,
  required TextEditingController controller,
  required String hint,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          fontFamily: 'Hiragino Sans',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        scrollPadding: const EdgeInsets.only(bottom: 200),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontFamily: 'Hiragino Sans',
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            color: Colors.white.withOpacity(0.3),
            fontSize: 14,
            fontFamily: 'Hiragino Sans',
          ),
          filled: true,
          fillColor: Colors.black.withOpacity(0.3),
          border: OutlineInputBorder(  // 🔧 修正：角を丸く
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(
              color: Color(0xFF1DB954),
              width: 2,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
        ),
      ),
    ],
  );
}

// 🆕 新規追加メソッド：シンプルなURLフィールド（統一スタイル）
Widget _buildSimpleTaskUrlField({
  required String label,
  required TextEditingController controller,
  required String hint,
  required int taskIndex,
}) {
  final hasUrl = controller.text.trim().isNotEmpty;
  
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'URL',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              fontFamily: 'Hiragino Sans',
            ),
          ),
          if (hasUrl)
            GestureDetector(
              onTap: () {
                setState(() {
                  controller.clear();
                });
                _showMessage('URL cleared', isSuccess: true);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.clear,
                      color: Colors.red.withOpacity(0.8),
                      size: 12,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Clear',
                      style: TextStyle(
                        color: Colors.red.withOpacity(0.8),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        scrollPadding: const EdgeInsets.only(bottom: 200),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontFamily: 'Hiragino Sans',
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            color: Colors.white.withOpacity(0.3),
            fontSize: 14,
            fontFamily: 'Hiragino Sans',
          ),
          filled: true,
          fillColor: Colors.black.withOpacity(0.3),
          border: OutlineInputBorder(  // 🔧 修正：角を丸く
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(
              color: Color(0xFF1DB954),
              width: 2,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
        ),
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        onChanged: (value) {
          setState(() {});
        },
      ),
    ],
  );
}

// 🆕 新規追加メソッド：シンプルな時間選択（統一スタイル、イラストなし）
Widget _buildSimpleTimeSelection(int index) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Duration',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          fontFamily: 'Hiragino Sans',
        ),
      ),
      
      const SizedBox(height: 8),
      
      Row(
        children: [
          _buildDurationButton(index, 1),
          const SizedBox(width: 12),
          _buildDurationButton(index, 3),
          const SizedBox(width: 12),
          _buildDurationButton(index, 5),
        ],
      ),
    ],
  );
}

  Widget _buildDurationButton(int taskIndex, int duration) {
  final isSelected = _tasks[taskIndex].duration == duration;
  const taskColor = Color(0xFF1DB954);
  
  return Expanded(
    child: GestureDetector(
      onTap: () {
        setState(() {
          _tasks[taskIndex] = _tasks[taskIndex].copyWith(duration: duration);
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? taskColor : Colors.black.withOpacity(0.3),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '${duration}min',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white.withOpacity(0.7),
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFamily: 'Hiragino Sans',
          ),
        ),
      ),
    ),
  );
}

Widget _buildTriggerSection(int index) {
  final trigger = index < _taskTriggers.length ? _taskTriggers[index] : null;
  final isEnabled = trigger != null;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // ヘッダー行 (ラベル + トグル)
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'Trigger',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              fontFamily: 'Hiragino Sans',
            ),
          ),
          Switch(
            value: isEnabled,
            onChanged: (_) {
              setState(() {
                if (isEnabled) {
                  _taskTriggers[index] = null;
                } else {
                  _taskTriggers[index] = TriggerItem(
                    name: 'Wake Up',
                    emoji: '☀️',
                    time: const TimeOfDay(hour: 7, minute: 0),
                  );
                }
              });
            },
            activeColor: const Color(0xFF1DB954),
            activeTrackColor: const Color(0xFF1DB954).withOpacity(0.35),
            inactiveThumbColor: Colors.white60,
            inactiveTrackColor: Colors.white12,
          ),
        ],
      ),

      if (isEnabled) ...[
        const SizedBox(height: 12),

        // トリガー名ピッカー
        const Text(
          'Trigger name',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontFamily: 'Hiragino Sans',
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () => _showTriggerNamePicker(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Text(
                  trigger.emoji,
                  style: const TextStyle(fontSize: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trigger.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontFamily: 'Hiragino Sans',
                    ),
                  ),
                ),
                Icon(
                  Icons.expand_more,
                  color: Colors.white.withOpacity(0.5),
                  size: 20,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // 通知時間
        const Text(
          'Notification time',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontFamily: 'Hiragino Sans',
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () => _showTimePicker(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.access_time,
                  color: Color(0xFF1DB954),
                  size: 18,
                ),
                const SizedBox(width: 10),
                Text(
                  '${trigger.time.hour.toString().padLeft(2, '0')}:${trigger.time.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontFamily: 'Hiragino Sans',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );
}

Future<void> _showTriggerNamePicker(int index) async {
  final trigger = _taskTriggers[index];
  if (trigger == null) return;

  final customController = TextEditingController(
    text: _triggerPresets.any((p) => p.$1 == trigger.name) ? '' : trigger.name,
  );

  await showModalBottomSheet(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Select Trigger',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Hiragino Sans',
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: _triggerPresets.map((preset) {
                    final isCustom = preset.$1 == 'Custom';
                    return ListTile(
                      leading: Text(preset.$2, style: const TextStyle(fontSize: 22)),
                      title: Text(
                        preset.$1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Hiragino Sans',
                        ),
                      ),
                      trailing: trigger.name == preset.$1
                          ? const Icon(Icons.check, color: Color(0xFF1DB954))
                          : null,
                      onTap: () {
                        if (isCustom) {
                          Navigator.pop(ctx);
                          _showCustomTriggerDialog(index);
                        } else {
                          setState(() {
                            _taskTriggers[index] = TriggerItem(
                              name: preset.$1,
                              emoji: preset.$2,
                              time: trigger.time,
                            );
                          });
                          Navigator.pop(ctx);
                        }
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

static const _customTriggerEmojis = [
  '⚡','🌅','☀️','🌙','🌟','✨','🔥','💫',
  '💪','🏃','🧘','🏋️','🚴','🤸','🏊','🧗',
  '🍳','🥗','🍱','🍽️','☕','🧃','🍵','🥤',
  '🪥','🦷','🚿','🛁','💊','🧴','🪒','🛌',
  '📚','✍️','💻','📱','🎵','🎸','🎨','🎯',
  '🚶','🏢','🏠','🚗','🚌','✈️','🧹','🗂️',
  '📝','💡','🔔','⏰','🗓️','💰','❤️','🤝',
];

Future<void> _showCustomTriggerDialog(int index) async {
  final trigger = _taskTriggers[index];
  if (trigger == null) return;

  final nameController = TextEditingController(
    text: _triggerPresets.any((p) => p.$1 == trigger.name) ? '' : trigger.name,
  );
  String selectedEmoji = trigger.emoji;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF1A1A2E),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  // ハンドル
                  Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // タイトル + 選択済み絵文字
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        // 選択中の絵文字（大）
                        Container(
                          width: 56, height: 56,
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            selectedEmoji,
                            style: const TextStyle(fontSize: 32),
                          ),
                        ),
                        const SizedBox(width: 16),
                        // 名前フィールド
                        Expanded(
                          child: TextField(
                            controller: nameController,
                            autofocus: true,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontFamily: 'Hiragino Sans',
                            ),
                            decoration: InputDecoration(
                              hintText: 'Trigger name',
                              hintStyle: const TextStyle(color: Colors.white38),
                              filled: true,
                              fillColor: Colors.white10,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // 絵文字グリッド
                  SizedBox(
                    height: 220,
                    child: GridView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 8,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                      ),
                      itemCount: _customTriggerEmojis.length,
                      itemBuilder: (_, i) {
                        final emoji = _customTriggerEmojis[i];
                        final isSelected = emoji == selectedEmoji;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedEmoji = emoji),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF1DB954).withOpacity(0.25)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: isSelected
                                  ? Border.all(
                                      color: const Color(0xFF1DB954),
                                      width: 1.5,
                                    )
                                  : null,
                            ),
                            alignment: Alignment.center,
                            child: Text(emoji, style: const TextStyle(fontSize: 22)),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 保存ボタン
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: SizedBox(
                      width: double.infinity,
                      child: GestureDetector(
                        onTap: () {
                          final name = nameController.text.trim();
                          if (name.isNotEmpty) {
                            setState(() {
                              _taskTriggers[index] = TriggerItem(
                                name: name,
                                emoji: selectedEmoji,
                                time: trigger.time,
                              );
                            });
                          }
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1DB954),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'Save',
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'Hiragino Sans',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _showTimePicker(int index) async {
  final trigger = _taskTriggers[index];
  if (trigger == null) return;

  final picked = await showTimePicker(
    context: context,
    initialTime: trigger.time,
    builder: (context, child) => Theme(
      data: ThemeData.dark().copyWith(
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1DB954),
          onSurface: Colors.white,
        ),
      ),
      child: child!,
    ),
  );

  if (picked != null) {
    setState(() {
      _taskTriggers[index] = TriggerItem(
        name: trigger.name,
        emoji: trigger.emoji,
        time: picked,
      );
    });
  }
}

  Widget _buildSettingField({
  required String label,
  required TextEditingController controller,
  required String hint,
  int maxLines = 1,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: Colors.white.withOpacity(0.9),
          fontSize: 14,
          fontWeight: FontWeight.w500,
          fontFamily: 'Hiragino Sans',
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        scrollPadding: const EdgeInsets.only(bottom: 200),
        maxLines: maxLines,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontFamily: 'Hiragino Sans',
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            color: Colors.white.withOpacity(0.4),
            fontFamily: 'Hiragino Sans',
          ),
          filled: true,
          fillColor: Colors.black.withOpacity(0.2),
          border: InputBorder.none,  // 🔧 修正：枠を削除
          enabledBorder: InputBorder.none,  // 🔧 追加
          focusedBorder: UnderlineInputBorder(  // 🔧 修正：フォーカス時は下線のみ
            borderSide: const BorderSide(
              color: Color(0xFF1DB954),
              width: 2,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
      ),
    ],
  );
}




  Widget _buildDeleteSection() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 🔧 修正：セクションヘッダー（枠なし）
      Row(
        children: [
          Container(
            width: 4,
            height: 20,
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Danger Zone',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
            letterSpacing: -0.2,
              fontWeight: FontWeight.w600,
              fontFamily: 'Hiragino Sans',
            ),
          ),
        ],
      ),
      
      const SizedBox(height: 20),
      
      Text(
        'Deleting this album cannot be undone.',
        style: TextStyle(
          color: Colors.white.withOpacity(0.8),
          fontSize: 14,
          height: 1.5,
          fontFamily: 'Hiragino Sans',
        ),
      ),
      
      const SizedBox(height: 20),
      
      Center(
        child: GestureDetector(
          onTap: _showDeleteConfirmDialog,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.red.withOpacity(0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.delete_forever,
                  color: Colors.red,
                  size: 22,
                ),
                SizedBox(width: 12),
                Text(
                  'Delete This Album',
                  style: TextStyle(
                    color: Colors.red,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Hiragino Sans',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

// 🆕 新規追加メソッド：タスクの順序変更
void _onReorderTasks(int oldIndex, int newIndex) {
  setState(() {
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    
    final task = _tasks.removeAt(oldIndex);
    _tasks.insert(newIndex, task);

    final titleController = _taskTitleControllers.removeAt(oldIndex);
    _taskTitleControllers.insert(newIndex, titleController);

    final urlController = _taskUrlControllers.removeAt(oldIndex);
    _taskUrlControllers.insert(newIndex, urlController);

    final trigger = _taskTriggers.removeAt(oldIndex);
    _taskTriggers.insert(newIndex, trigger);
  });
}

void _addNewTask() {
  if (_tasks.length >= 10) {
    _showMessage('Maximum 10 tasks allowed', isSuccess: false);
    return;
  }
  
  setState(() {
    // 🔧 修正：新しいタスクに一意のIDを生成
    final newTaskId = 'task_${DateTime.now().millisecondsSinceEpoch}_${_tasks.length}';
    
    _tasks.add(TaskItem(
      id: newTaskId, // 🔧 追加：一意のIDを設定
      title: 'Task ${_tasks.length + 1}',
      description: '',
      color: const Color(0xFF1DB954),
      duration: 3,
      assistUrl: null,
      lyricNotes: null, // 🔧 追加：初期値null
    ));
    
    _taskTitleControllers.add(TextEditingController(text: 'Task ${_tasks.length}'));
    _taskUrlControllers.add(TextEditingController(text: ''));
  });
  
  _showMessage('Task added', isSuccess: true);
}

// 🆕 新規追加メソッド：タスクを削除
void _removeTask(int index) {
  if (_tasks.length <= 1) {
    _showMessage('At least one task is required', isSuccess: false);
    return;
  }
  
  setState(() {
    _tasks.removeAt(index);
    _taskTitleControllers[index].dispose();
    _taskTitleControllers.removeAt(index);
    _taskUrlControllers[index].dispose();
    _taskUrlControllers.removeAt(index);
  });
  
  _showMessage('Task deleted', isSuccess: true);
}

// 🆕 新規追加メソッド：削除確認ダイアログ
void _showDeleteConfirmDialog() {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) {
      return AlertDialog(
        backgroundColor: const Color(0xFF282828),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.warning_rounded,
                color: Colors.red,
                size: 28,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Delete Album',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
            letterSpacing: -0.3,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Hiragino Sans',
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to delete "${_idealSelfController.text}"?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w500,
                fontFamily: 'Hiragino Sans',
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.red.withOpacity(0.3),
                  width: 1,
                ),
              ),
              child: const Text(
  '⚠️ This action cannot be undone.\n\n''• All album data will be deleted\n''• Task history will be removed',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  height: 1.5,
                  fontFamily: 'Hiragino Sans',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 16,
                fontWeight: FontWeight.w500,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _deleteAlbum();
            },
            style: TextButton.styleFrom(
              backgroundColor: Colors.red.withOpacity(0.2),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: Colors.red,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                fontFamily: 'Hiragino Sans',
              ),
            ),
          ),
        ],
      );
    },
  );
}

// 🆕 新規追加メソッド：アルバム削除処理
void _deleteAlbum() async {
  if (widget.onDelete != null) {
    // 親ウィジェットの削除処理を呼び出し
    widget.onDelete!();
  } else {
    // フォールバック：直接削除処理
    if (widget.albumId != null) {
      try {
        await _dataService.deleteSingleAlbum(widget.albumId!);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '"${_idealSelfController.text}" was deleted',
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
              duration: const Duration(seconds: 2),
            ),
          );
          
          // 設定画面を閉じる
          if (widget.onClose != null) {
            widget.onClose!();
          } else {
            Navigator.of(context).pop();
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to delete'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }
}

  // 🆕 新規追加メソッド：アルバム画像から色を抽出
Future<void> _extractColorsFromImage() async {
  if (_isExtractingColors) return;
  
  setState(() {
    _isExtractingColors = true;
  });
  
  try {
    ImageProvider? imageProvider;
    
    // 画像ソースを決定
    if (_imageBytes != null) {
      imageProvider = MemoryImage(_imageBytes!);
    } else if (_albumImage != null && _albumImage!.existsSync()) {
      imageProvider = FileImage(_albumImage!);
    }
    
    if (imageProvider != null) {
      final PaletteGenerator paletteGenerator = await PaletteGenerator.fromImageProvider(
        imageProvider,
        size: const Size(200, 200),
        maximumColorCount: 16,
      );
      
      if (mounted) {
        Color selectedColor = const Color(0xFF2D1B69); // フォールバック
        
        // 彩度をチェックする関数
        double getSaturation(Color color) {
          final r = color.red / 255.0;
          final g = color.green / 255.0;
          final b = color.blue / 255.0;
          
          final max = [r, g, b].reduce((a, b) => a > b ? a : b);
          final min = [r, g, b].reduce((a, b) => a < b ? a : b);
          
          if (max == 0) return 0;
          return (max - min) / max;
        }
        
        // 色をスコアリング
        double scoreColor(PaletteColor paletteColor) {
          final color = paletteColor.color;
          final population = paletteColor.population;
          final saturation = getSaturation(color);
          final luminance = color.computeLuminance();
          
          double score = 0;
          
          if (population < 500) {
            score -= 300;
          }
          
          score += saturation * 100;
          
          if (saturation > 0.15) {
            score += (population / 1000) * 100;
          }
          
          if (luminance > 0.15 && luminance < 0.7) {
            score += 30;
          }
          
          if (saturation < 0.15) {
            score -= 200;
          }
          
          if (luminance > 0.8) {
            score -= 100;
          }
          
          return score;
        }
        
        // 全ての色をスコアリングして最適な色を選択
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
        }
        
        setState(() {
          _dominantColor = selectedColor;
          _accentColor = Colors.black;
          _isExtractingColors = false;
        });
      }
    } else {
      setState(() {
        _dominantColor = const Color(0xFF2D1B69);
        _accentColor = Colors.black;
        _isExtractingColors = false;
      });
    }
  } catch (e) {
    print('❌ 色抽出エラー: $e');
    setState(() {
      _dominantColor = const Color(0xFF2D1B69);
      _accentColor = Colors.black;
      _isExtractingColors = false;
    });
  }
}



// 🆕 新規追加メソッド：アルバム情報セクション
Widget _buildAlbumInfoSection() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 🔧 修正：セクションヘッダー（統一スタイル）
      Row(
        children: [
          Container(
            width: 4,
            height: 20,
            decoration: BoxDecoration(
              color: _dominantColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Album Name',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
            letterSpacing: -0.2,
              fontWeight: FontWeight.w600,
              fontFamily: 'Hiragino Sans',
            ),
          ),
        ],
      ),
      
      const SizedBox(height: 20),
      
      // 入力フィールド
      TextField(
        controller: _idealSelfController,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontFamily: 'Hiragino Sans',
        ),
        decoration: InputDecoration(
          hintText: 'Enter album name',
          hintStyle: TextStyle(
            color: Colors.white.withOpacity(0.4),
            fontFamily: 'Hiragino Sans',
          ),
          filled: true,
          fillColor: Colors.black.withOpacity(0.2),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(
              color: Color(0xFF1DB954),
              width: 2,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
      ),
    ],
  );
}




}