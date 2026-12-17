import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

/// «In Debt» — the school ticked the box for the student on screen, so the
/// backend closes the whole app for that student and their parent (only the
/// account, the child switcher and the tuition endpoints stay open).
///
/// The server says so in two ways, both read by `DebtLockInterceptor`:
///   * every closed `api/v1/*` call answers `403` with
///     `"locked_reason": "debt"` and no data;
///   * every `api/v1/*` answer for a student / parent account carries
///     `"debt_lock": {"locked": true|false, ...}` — including `/selectChild`,
///     which the 5-second status poll calls, so the app also learns when the
///     box is cleared and opens again without a restart.
///
/// Backend: `App\Http\Middleware\ApiInDebtGate` (13–15.11.2026).
class DebtLock extends Equatable {
  /// The student the lock is about (`users.user_id` on the server).
  final int? studentId;

  /// Server-side title and note, already in the app's language (`?lang=`).
  /// Empty when the server sent none — the gate then uses its own strings.
  final String title;
  final String note;

  const DebtLock({this.studentId, this.title = '', this.note = ''});

  factory DebtLock.fromJson(Map<dynamic, dynamic> json) {
    String text(dynamic v) => v == null ? '' : v.toString().trim();
    return DebtLock(
      studentId: int.tryParse(json['student_id']?.toString() ?? ''),
      title: text(json['locked_text']),
      note: text(json['locked_note']),
    );
  }

  @override
  List<Object?> get props => [studentId, title, note];
}

/// The current lock, app-wide. One instance, like `LocaleController`: the
/// network layer writes it, `DebtLockGate` listens to it.
class DebtLockController extends ChangeNotifier {
  DebtLockController();

  static final DebtLockController instance = DebtLockController();

  DebtLock? _lock;

  /// The lock in force, or null when the app is open.
  DebtLock? get current => _lock;

  bool get isLocked => _lock != null;

  void lock(DebtLock value) {
    if (_lock == value) return;
    _lock = value;
    notifyListeners();
  }

  void clear() {
    if (_lock == null) return;
    _lock = null;
    notifyListeners();
  }
}
