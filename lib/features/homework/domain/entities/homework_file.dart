import 'package:equatable/equatable.dart';

/// One file the teacher attached to a homework (an entry of `documents`).
class HomeworkFile extends Equatable {
  /// Absolute URL, already percent-encoded by the server.
  final String url;

  /// The original file name. Null when only the old `document` field came.
  final String? name;

  const HomeworkFile({required this.url, this.name});

  @override
  List<Object?> get props => [url, name];
}
