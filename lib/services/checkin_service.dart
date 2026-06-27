// services/checkin_service.dart
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/daily_checkin.dart';

class CheckinService {
  static const String _keyPrefix = 'daily_checkin_';

  String _dateKey(String date) => '$_keyPrefix$date';

  Future<DailyCheckin?> getTodayCheckin(String date) async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_dateKey(date));
    if (json == null) return null;
    return DailyCheckin.fromJson(jsonDecode(json));
  }

  Future<void> saveMorningCheckin(
    String date,
    String ideal,
    List<String> notToDo, {
    String? selectedTaskId,
    String? selectedAlbumId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await getTodayCheckin(date);
    final checkin = (existing ?? DailyCheckin(date: date)).copyWith(
      morningIdeal: ideal,
      notToDoList: notToDo.where((s) => s.trim().isNotEmpty).toList(),
      selectedTaskId: selectedTaskId,
      selectedAlbumId: selectedAlbumId,
      clearSelectedTask: selectedTaskId == null,
      morningTime: DateTime.now(),
    );
    await prefs.setString(_dateKey(date), jsonEncode(checkin.toJson()));
  }

  Future<void> saveEveningCheckin(
    String date,
    String reflection,
    String tomorrowNote,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await getTodayCheckin(date);
    final checkin = (existing ?? DailyCheckin(date: date)).copyWith(
      eveningReflection: reflection,
      tomorrowNote: tomorrowNote,
      eveningTime: DateTime.now(),
    );
    await prefs.setString(_dateKey(date), jsonEncode(checkin.toJson()));
  }

  Future<String?> getYesterdayTomorrowNote() async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final date =
        '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';
    final checkin = await getTodayCheckin(date);
    final note = checkin?.tomorrowNote.trim();
    if (note == null || note.isEmpty) return null;
    return note;
  }
}
