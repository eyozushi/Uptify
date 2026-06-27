// screens/evening_review_screen.dart
import 'package:flutter/material.dart';
import 'package:auto_size_text/auto_size_text.dart';
import '../services/checkin_service.dart';

class EveningReviewScreen extends StatefulWidget {
  final VoidCallback onClose;
  final VoidCallback? onSwitchToMorning;

  const EveningReviewScreen({
    super.key,
    required this.onClose,
    this.onSwitchToMorning,
  });

  @override
  State<EveningReviewScreen> createState() => _EveningReviewScreenState();
}

class _EveningReviewScreenState extends State<EveningReviewScreen> {
  static const Color _accent = Color(0xFF1DB954);
  static const String _font = 'Hiragino Sans';

  final _headingGroup = AutoSizeGroup();

  final _checkinService = CheckinService();
  final _reflectionController = TextEditingController();
  final _tomorrowController = TextEditingController();
  final _reflectionScrollController = ScrollController();
  final _tomorrowScrollController = ScrollController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hadExistingData = false;

  String _lastValidReflection = '';
  String _lastValidTomorrow = '';
  bool _isReverting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reflectionController.removeListener(_onReflectionChanged);
    _tomorrowController.removeListener(_onTomorrowChanged);
    _reflectionController.dispose();
    _tomorrowController.dispose();
    _reflectionScrollController.dispose();
    _tomorrowScrollController.dispose();
    super.dispose();
  }

  String _todayDate() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _load() async {
    final existing = await _checkinService.getTodayCheckin(_todayDate());
    if (mounted) {
      if (existing != null) {
        _hadExistingData = existing.eveningReflection.isNotEmpty ||
            existing.tomorrowNote.isNotEmpty;
        _reflectionController.text = existing.eveningReflection;
        _tomorrowController.text = existing.tomorrowNote;
      }
      setState(() => _isLoading = false);
      _lastValidReflection = _reflectionController.text;
      _lastValidTomorrow = _tomorrowController.text;
      _reflectionController.addListener(_onReflectionChanged);
      _tomorrowController.addListener(_onTomorrowChanged);
    }
  }

  void _onReflectionChanged() {
    if (_isReverting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isReverting) return;
      if (_reflectionScrollController.hasClients &&
          _reflectionScrollController.position.maxScrollExtent > 0) {
        _isReverting = true;
        _reflectionController.value = TextEditingValue(
          text: _lastValidReflection,
          selection: TextSelection.collapsed(offset: _lastValidReflection.length),
        );
        _isReverting = false;
      } else {
        _lastValidReflection = _reflectionController.text;
      }
    });
  }

  void _onTomorrowChanged() {
    if (_isReverting) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isReverting) return;
      if (_tomorrowScrollController.hasClients &&
          _tomorrowScrollController.position.maxScrollExtent > 0) {
        _isReverting = true;
        _tomorrowController.value = TextEditingValue(
          text: _lastValidTomorrow,
          selection: TextSelection.collapsed(offset: _lastValidTomorrow.length),
        );
        _isReverting = false;
      } else {
        _lastValidTomorrow = _tomorrowController.text;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    await _checkinService.saveEveningCheckin(
      _todayDate(),
      _reflectionController.text.trim(),
      _tomorrowController.text.trim(),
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
    final buttonLabel = _hadExistingData ? 'Save Changes' : 'Good work today';

    return SafeArea(
      bottom: false,
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ヘッダー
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
                    'Tonight',
                    style: TextStyle(
                      fontFamily: _font,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (widget.onSwitchToMorning != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: IconButton(
                          icon: const Icon(
                            Icons.wb_sunny_outlined,
                            color: Colors.white38,
                            size: 22,
                          ),
                          onPressed: widget.onSwitchToMorning,
                          splashRadius: 20,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // 固定コンテンツ
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AutoSizeText(
                    'How was your day?',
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
                    controller: _reflectionController,
                    scrollController: _reflectionScrollController,
                    maxLines: 3,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 15,
                      color: Colors.white,
                      height: 1.6,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Reflect freely',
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
                    'What do you want tomorrow to be like?',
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
                  const SizedBox(height: 6),
                  const Text(
                    "Shown in tomorrow morning's notification",
                    style: TextStyle(
                      fontFamily: _font,
                      fontSize: 12,
                      color: Colors.white30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tomorrowController,
                    scrollController: _tomorrowScrollController,
                    maxLines: 3,
                    style: const TextStyle(
                      fontFamily: _font,
                      fontSize: 15,
                      color: Colors.white,
                      height: 1.6,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Optional',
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
                ],
              ),
            ),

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
}
