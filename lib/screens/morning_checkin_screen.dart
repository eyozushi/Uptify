// screens/morning_checkin_screen.dart
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:auto_size_text/auto_size_text.dart';
import '../models/task_item.dart';
import '../services/checkin_service.dart';
import '../services/data_service.dart';
import 'evening_review_screen.dart';

class _FlipRoute extends PageRouteBuilder {
  final Widget page;
  _FlipRoute({required this.page})
      : super(
          pageBuilder: (_, __, ___) => page,
          transitionDuration: const Duration(milliseconds: 400),
          reverseTransitionDuration: const Duration(milliseconds: 400),
          transitionsBuilder: (_, animation, __, child) {
            final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
            final fade = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
            final scale = Tween<double>(begin: 1.06, end: 1.0).animate(curved);
            return FadeTransition(
              opacity: fade,
              child: ScaleTransition(scale: scale, child: child),
            );
          },
        );
}

class _TaskPickerItem {
  final String taskId;
  final String taskTitle;
  final Color taskColor;
  final Uint8List? coverImage;
  final String? albumId;

  const _TaskPickerItem({
    required this.taskId,
    required this.taskTitle,
    required this.taskColor,
    this.coverImage,
    this.albumId,
  });
}

class MorningCheckinScreen extends StatefulWidget {
  final VoidCallback onClose;

  const MorningCheckinScreen({super.key, required this.onClose});

  @override
  State<MorningCheckinScreen> createState() => _MorningCheckinScreenState();
}

class _MorningCheckinScreenState extends State<MorningCheckinScreen> {
  static const Color _accent = Color(0xFF1DB954);
  static const String _font = 'Hiragino Sans';

  final _headingGroup = AutoSizeGroup();

  final _checkinService = CheckinService();
  final _dataService = DataService();
  final _idealController = TextEditingController();
  final _notToDoController = TextEditingController();
  final _idealScrollController = ScrollController();
  final _notToDoScrollController = ScrollController();
  late final PageController _taskPageController;

  List<_TaskPickerItem> _taskItems = [];
  String? _selectedTaskId;
  String? _selectedAlbumId;
  bool _isLoading = true;
  bool _isSaving = false;

  // 3行制限用
  String _lastValidIdeal = '';
  String _lastValidNotToDo = '';
  bool _isReverting = false;

  bool _hadExistingData = false;

  @override
  void initState() {
    super.initState();
    _taskPageController = PageController();
    _load();
  }

  @override
  void dispose() {
    _idealController.removeListener(_onIdealChanged);
    _notToDoController.removeListener(_onNotToDoChanged);
    _idealController.dispose();
    _notToDoController.dispose();
    _idealScrollController.dispose();
    _notToDoScrollController.dispose();
    _taskPageController.dispose();
    super.dispose();
  }

  void _onIdealChanged() {
    if (_isReverting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isReverting) return;
      if (_idealScrollController.hasClients &&
          _idealScrollController.position.maxScrollExtent > 0) {
        _isReverting = true;
        _idealController.value = TextEditingValue(
          text: _lastValidIdeal,
          selection: TextSelection.collapsed(offset: _lastValidIdeal.length),
        );
        _isReverting = false;
      } else {
        _lastValidIdeal = _idealController.text;
      }
    });
  }

  void _onNotToDoChanged() {
    if (_isReverting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isReverting) return;
      if (_notToDoScrollController.hasClients &&
          _notToDoScrollController.position.maxScrollExtent > 0) {
        _isReverting = true;
        _notToDoController.value = TextEditingValue(
          text: _lastValidNotToDo,
          selection: TextSelection.collapsed(offset: _lastValidNotToDo.length),
        );
        _isReverting = false;
      } else {
        _lastValidNotToDo = _notToDoController.text;
      }
    });
  }

  String _todayDate() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _load() async {
    final existing = await _checkinService.getTodayCheckin(_todayDate());
    final userData = await _dataService.loadUserData();
    final mainCover = await _dataService.loadImageBytes();
    final singleAlbums = await _dataService.loadSingleAlbums();

    final items = <_TaskPickerItem>[];

    if (userData['tasks'] is List) {
      final taskList = (userData['tasks'] as List)
          .map((t) => TaskItem.fromJson(Map<String, dynamic>.from(t)))
          .toList();
      for (final task in taskList) {
        items.add(_TaskPickerItem(
          taskId: task.id,
          taskTitle: task.title,
          taskColor: task.color,
          coverImage: mainCover,
          albumId: null,
        ));
      }
    }

    for (final album in singleAlbums) {
      for (final task in album.tasks) {
        items.add(_TaskPickerItem(
          taskId: task.id,
          taskTitle: task.title,
          taskColor: task.color,
          coverImage: album.albumCoverImage,
          albumId: album.id,
        ));
      }
    }

    int initialPage = 0;
    if (existing != null) {
      _hadExistingData = existing.morningIdeal.isNotEmpty ||
          existing.notToDoList.isNotEmpty ||
          existing.selectedTaskId != null;
      _idealController.text = existing.morningIdeal;
      if (existing.notToDoList.isNotEmpty) {
        _notToDoController.text = existing.notToDoList.first;
      }
      if (existing.selectedTaskId != null) {
        final idx = items.indexWhere(
          (t) => t.taskId == existing.selectedTaskId && t.albumId == existing.selectedAlbumId,
        );
        if (idx >= 0) {
          initialPage = idx + 1; // +1 for "なし" slot
          _selectedTaskId = existing.selectedTaskId;
          _selectedAlbumId = existing.selectedAlbumId;
        }
      }
    }

    if (mounted) {
      setState(() {
        _taskItems = items;
        _isLoading = false;
      });
      // 初期値を記録してからリスナーを登録（初期テキスト設定で制限が発火しないよう）
      _lastValidIdeal = _idealController.text;
      _lastValidNotToDo = _notToDoController.text;
      _idealController.addListener(_onIdealChanged);
      _notToDoController.addListener(_onNotToDoChanged);
      if (initialPage > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _taskPageController.jumpToPage(initialPage);
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    await _checkinService.saveMorningCheckin(
      _todayDate(),
      _idealController.text.trim(),
      [_notToDoController.text.trim()],
      selectedTaskId: _selectedTaskId,
      selectedAlbumId: _selectedAlbumId,
    );
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: _accent))
          : _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final buttonLabel = _hadExistingData ? 'Save Changes' : 'Start Your Day';

    return SafeArea(
      bottom: false,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ヘッダー：戻るボタン左 + タイトル中央 + 夜切り替え右
            SizedBox(
              height: 52,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: widget.onClose,
                      splashRadius: 20,
                    ),
                  ),
                  const Text(
                    "Vibe",
                    style: TextStyle(
                      fontFamily: _font,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: -0.2,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: IconButton(
                        icon: const Icon(
                          Icons.nightlight_round,
                          color: Colors.white38,
                          size: 22,
                        ),
                        onPressed: () {
                          Navigator.of(context).push(_FlipRoute(
                            page: EveningReviewScreen(
                              onClose: () => Navigator.of(context)
                                  .popUntil((r) => r.isFirst),
                              onSwitchToMorning: () =>
                                  Navigator.of(context).pop(),
                            ),
                          ));
                        },
                        splashRadius: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 固定コンテンツ（スクロールなし）
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AutoSizeText(
                    'What kind of day do you want today?',
                    maxLines: 1,
                    minFontSize: 10,
                    group: _headingGroup,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -1.0,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _idealController,
                    scrollController: _idealScrollController,
                    maxLines: 3,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 15,
                      color: Colors.white,
                      height: 1.6,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Write freely',
                      hintStyle: const TextStyle(
                        fontFamily: _font,
                        fontSize: 15,
                        color: Colors.white24,
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.all(16),
                    ),
                  ),
                  const SizedBox(height: 20),
                  AutoSizeText(
                    "What you won't do today",
                    maxLines: 1,
                    minFontSize: 10,
                    group: _headingGroup,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -1.0,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notToDoController,
                    scrollController: _notToDoScrollController,
                    maxLines: 3,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 15,
                      color: Colors.white,
                      height: 1.6,
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g. No social media',
                      hintStyle: const TextStyle(
                        fontFamily: _font,
                        fontSize: 15,
                        color: Colors.white24,
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.all(16),
                    ),
                  ),
                  if (_taskItems.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    AutoSizeText(
                      'What to do with free time?',
                      maxLines: 1,
                      minFontSize: 10,
                      group: _headingGroup,
                      style: const TextStyle(
                        fontFamily: _font,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -1.0,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),

            // タスクピッカー（Expandedで残りスペースを埋める・ここだけスクロール）
            if (_taskItems.isNotEmpty)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: _buildTaskPicker(),
                ),
              )
            else
              const Spacer(),

            // ボタン固定（底）
            Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.of(context).viewPadding.bottom),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                    elevation: 0,
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.black, strokeWidth: 2),
                        )
                      : Text(
                          buttonLabel,
                          style: const TextStyle(
                            fontFamily: _font,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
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

  Widget _buildTaskPicker() {
    final pageCount = _taskItems.length + 1;

    return PageView.builder(
      controller: _taskPageController,
      scrollDirection: Axis.vertical,
      itemCount: pageCount,
      onPageChanged: (index) {
        setState(() {
          if (index == 0) {
            _selectedTaskId = null;
            _selectedAlbumId = null;
          } else {
            final item = _taskItems[index - 1];
            _selectedTaskId = item.taskId;
            _selectedAlbumId = item.albumId;
          }
        });
      },
      itemBuilder: (context, index) {
        if (index == 0) return _buildNoneSlot();
        return _buildTaskSlot(_taskItems[index - 1]);
      },
    );
  }

  Widget _buildNoneSlot() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: double.infinity,
          color: Colors.white.withOpacity(0.06),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Colors.white30,
                size: 28,
              ),
              const SizedBox(height: 4),
              const Text(
                'Swipe to pick a task',
                style: TextStyle(
                  fontFamily: _font,
                  fontSize: 13,
                  color: Colors.white30,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTaskSlot(_TaskPickerItem item) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            item.coverImage != null
                ? Image.memory(item.coverImage!, fit: BoxFit.cover)
                : Container(
                    color: item.taskColor.withOpacity(0.25),
                    child: Icon(Icons.music_note, color: item.taskColor, size: 40),
                  ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(0.65),
                    ],
                    stops: const [0.45, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 14,
              bottom: 14,
              left: 60,
              child: Text(
                item.taskTitle,
                style: const TextStyle(
                  fontFamily: _font,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: -0.3,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                ),
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
