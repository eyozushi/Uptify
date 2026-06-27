// models/daily_checkin.dart
class DailyCheckin {
  final String date;
  final String morningIdeal;
  final List<String> notToDoList;
  final String eveningReflection;
  final String tomorrowNote;
  final String? selectedTaskId;
  final String? selectedAlbumId; // null = メインのドリームアルバム
  final DateTime? morningTime;
  final DateTime? eveningTime;

  const DailyCheckin({
    required this.date,
    this.morningIdeal = '',
    this.notToDoList = const [],
    this.eveningReflection = '',
    this.tomorrowNote = '',
    this.selectedTaskId,
    this.selectedAlbumId,
    this.morningTime,
    this.eveningTime,
  });

  Map<String, dynamic> toJson() {
    return {
      'date': date,
      'morningIdeal': morningIdeal,
      'notToDoList': notToDoList,
      'eveningReflection': eveningReflection,
      'tomorrowNote': tomorrowNote,
      'selectedTaskId': selectedTaskId,
      'selectedAlbumId': selectedAlbumId,
      'morningTime': morningTime?.toIso8601String(),
      'eveningTime': eveningTime?.toIso8601String(),
    };
  }

  factory DailyCheckin.fromJson(Map<String, dynamic> json) {
    return DailyCheckin(
      date: json['date'] ?? '',
      morningIdeal: json['morningIdeal'] ?? '',
      notToDoList: json['notToDoList'] != null
          ? List<String>.from(json['notToDoList'])
          : [],
      eveningReflection: json['eveningReflection'] ?? '',
      tomorrowNote: json['tomorrowNote'] ?? '',
      selectedTaskId: json['selectedTaskId'],
      selectedAlbumId: json['selectedAlbumId'],
      morningTime: json['morningTime'] != null
          ? DateTime.parse(json['morningTime'])
          : null,
      eveningTime: json['eveningTime'] != null
          ? DateTime.parse(json['eveningTime'])
          : null,
    );
  }

  DailyCheckin copyWith({
    String? morningIdeal,
    List<String>? notToDoList,
    String? eveningReflection,
    String? tomorrowNote,
    String? selectedTaskId,
    String? selectedAlbumId,
    bool clearSelectedTask = false,
    DateTime? morningTime,
    DateTime? eveningTime,
  }) {
    return DailyCheckin(
      date: date,
      morningIdeal: morningIdeal ?? this.morningIdeal,
      notToDoList: notToDoList ?? this.notToDoList,
      eveningReflection: eveningReflection ?? this.eveningReflection,
      tomorrowNote: tomorrowNote ?? this.tomorrowNote,
      selectedTaskId: clearSelectedTask ? null : (selectedTaskId ?? this.selectedTaskId),
      selectedAlbumId: clearSelectedTask ? null : (selectedAlbumId ?? this.selectedAlbumId),
      morningTime: morningTime ?? this.morningTime,
      eveningTime: eveningTime ?? this.eveningTime,
    );
  }
}
