import 'dart:convert';
import 'dart:typed_data';

import 'package:bsbschool/core/error/failures.dart';
import 'package:bsbschool/core/network/api_client.dart';
import 'package:bsbschool/core/network/debt_lock.dart';
import 'package:bsbschool/core/storage/token_storage.dart';
import 'package:bsbschool/dr/theme/dr_theme.dart';
import 'package:bsbschool/dr/widgets/debt_lock_gate.dart';
import 'package:bsbschool/features/auth/domain/entities/auth_user.dart';
import 'package:bsbschool/features/auth/domain/entities/child_account.dart';
import 'package:bsbschool/features/auth/domain/repositories/auth_repository.dart';
import 'package:bsbschool/features/auth/domain/usecases/login_user.dart';
import 'package:bsbschool/features/auth/domain/usecases/logout_user.dart';
import 'package:bsbschool/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:bsbschool/l10n/app_localizations.dart';
import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «In Debt» on the site (`ApiInDebtGate`, 13–15.11.2026): a closed call…
const _closed = {
  'success': false,
  'locked': true,
  'locked_reason': 'debt',
  'message': 'Kabinet borca görə bağlıdır. Ətraflı məlumat üçün məktəblə əlaqə saxlayın.',
  'locked_text': 'Kabinet borca görə bağlıdır',
  'locked_note': 'Təhsil haqqı üzrə borc olduğu üçün kabinetin bölmələri bağlanıb.',
  'student_id': 3139,
  'debt_lock': {
    'locked': true,
    'student_id': 3139,
    'locked_text': 'Kabinet borca görə bağlıdır',
    'locked_note': 'Təhsil haqqı üzrə borc olduğu üçün kabinetin bölmələri bağlanıb.',
  },
};

/// …the status poll (`/selectChild`, always open) while the box is ticked…
const _pollLocked = {
  'success': true,
  'debt_lock': {
    'locked': true,
    'student_id': 3139,
    'locked_text': 'Kabinet borca görə bağlıdır',
    'locked_note': 'Təhsil haqqı üzrə borc olduğu üçün kabinetin bölmələri bağlanıb.',
  },
};

/// …and once it is cleared.
const _pollOpen = {
  'success': true,
  'debt_lock': {'locked': false},
};

/// Answers every request with [body] / [status].
class _Adapter implements HttpClientAdapter {
  Map<String, dynamic> body = const {'success': true};
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _current = ChildAccount(
  childId: 3139,
  childName: 'Rashad',
  childSurname: 'Ali',
  className: 'Class Group 7',
  isActive: 'yes',
);

const _sibling = ChildAccount(
  childId: 3158,
  childName: 'Melek',
  childSurname: 'Chalabi',
  className: 'Class Group 8',
  isActive: 'yes',
);

class _ParentRepository implements AuthRepository {
  final selected = <int>[];

  @override
  bool get isLoggedIn => true;

  @override
  AuthUser? get currentUser => AuthUser(
        id: _current.childId,
        name: 'Ceyhun Alizade',
        childName: _current.fullName,
        role: 'parent',
        email: 'parent@bsb.edu.az',
        children: const [_current, _sibling],
      );

  @override
  ChildAccount? get activeChild => _current;

  @override
  Future<Either<Failure, Unit>> selectChild(int childId) async {
    selected.add(childId);
    return const Right(unit);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('DebtLockInterceptor (through the app client)', () {
    late _Adapter adapter;
    late Dio dio;
    late DebtLockController lock;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      adapter = _Adapter();
      lock = DebtLockController();
      dio = ApiClient(TokenStorageImpl(prefs), debtLock: lock).dio
        ..httpClientAdapter = adapter;
    });

    test('a closed call (403, locked_reason=debt) locks, with the server text', () async {
      adapter
        ..status = 403
        ..body = _closed;
      final r = await dio.get('/homework');

      expect(r.statusCode, 403);
      expect(lock.isLocked, isTrue);
      expect(lock.current!.studentId, 3139);
      expect(lock.current!.title, 'Kabinet borca görə bağlıdır');
    });

    test('the poll locks and, once the box is cleared, opens again', () async {
      adapter.body = _pollLocked;
      await dio.post('/selectChild', data: {'child_id': 3139});
      expect(lock.isLocked, isTrue);

      adapter.body = _pollOpen;
      await dio.post('/selectChild', data: {'child_id': 3139});
      expect(lock.isLocked, isFalse);
    });

    test('a response that says nothing about the lock leaves it alone', () async {
      adapter.body = _pollLocked;
      await dio.post('/selectChild', data: {'child_id': 3139});

      adapter.body = const {'success': true, 'data': []};
      await dio.get('/appVersion');
      expect(lock.isLocked, isTrue);
    });

    test('a login, a logout and a 401 start clean', () async {
      for (final step in <Future<void> Function()>[
        () => dio.post('/login', data: {'email': 'a@b.c', 'password': 'x'}),
        () => dio.post('/logout'),
        () async {
          adapter
            ..status = 401
            ..body = const {'message': 'Unauthenticated.'};
          await dio.get('/homework');
        },
      ]) {
        adapter
          ..status = 200
          ..body = _pollLocked;
        await dio.post('/selectChild', data: {'child_id': 3139});
        expect(lock.isLocked, isTrue);

        adapter.body = const {'success': true};
        await step();
        expect(lock.isLocked, isFalse);
      }
    });
  });

  group('DebtLockGate', () {
    final l10n = lookupAppL10n(const Locale('az'));
    late _ParentRepository repository;
    late DebtLockController lock;

    Future<void> pumpGate(WidgetTester tester) async {
      repository = _ParentRepository();
      lock = DebtLockController();
      final auth = AuthBloc(
        loginUser: LoginUser(repository),
        logoutUser: LogoutUser(repository),
        repository: repository,
      )..add(const AuthCheckRequested());
      await auth.stream.first;
      addTearDown(auth.close);

      await tester.pumpWidget(BlocProvider<AuthBloc>.value(
        value: auth,
        child: MaterialApp(
          theme: DrTheme.dark,
          locale: const Locale('az'),
          supportedLocales: AppL10n.supportedLocales,
          localizationsDelegates: AppL10n.localizationsDelegates,
          home: DebtLockGate(
            controller: lock,
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(
                          body: Text('HOMEWORK DETAIL'),
                        ),
                      ),
                    ),
                    child: const Text('APP CONTENT'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('no lock — the app as usual', (tester) async {
      await pumpGate(tester);
      expect(find.text('APP CONTENT'), findsOneWidget);
      expect(find.text(l10n.debtLockedRefresh), findsNothing);
    });

    testWidgets('locked — nothing of the app; text, web hint, refresh, sibling, logout', (tester) async {
      await pumpGate(tester);
      lock.lock(DebtLock.fromJson(_pollLocked['debt_lock']! as Map));
      await tester.pumpAndSettle();

      expect(find.text('APP CONTENT'), findsNothing);
      expect(find.text('Kabinet borca görə bağlıdır'), findsOneWidget);
      expect(find.text(_current.fullName), findsOneWidget);
      expect(find.text(l10n.debtLockedWebHint), findsOneWidget);
      expect(find.text(l10n.debtLockedRefresh), findsOneWidget);
      expect(find.text(l10n.settingsLogout), findsOneWidget);
      expect(find.text(_sibling.fullName), findsOneWidget);

      await tester.tap(find.text(_sibling.fullName));
      await tester.pump();
      expect(repository.selected, [_sibling.childId]);
    });

    testWidgets('a lock that arrives over an open page closes it', (tester) async {
      await pumpGate(tester);
      await tester.tap(find.text('APP CONTENT'));
      await tester.pumpAndSettle();
      expect(find.text('HOMEWORK DETAIL'), findsOneWidget);

      lock.lock(DebtLock.fromJson(_closed));
      await tester.pumpAndSettle();

      expect(find.text('HOMEWORK DETAIL'), findsNothing);
      expect(find.text('Kabinet borca görə bağlıdır'), findsOneWidget);
    });

    testWidgets('the box cleared on the site — the app comes back', (tester) async {
      await pumpGate(tester);
      lock.lock(DebtLock.fromJson(_closed));
      await tester.pumpAndSettle();
      expect(find.text('APP CONTENT'), findsNothing);

      lock.clear();
      await tester.pumpAndSettle();
      expect(find.text('APP CONTENT'), findsOneWidget);
    });

    testWidgets('no server text — the app\'s own strings', (tester) async {
      await pumpGate(tester);
      lock.lock(const DebtLock(studentId: 3139));
      await tester.pumpAndSettle();
      expect(find.text(l10n.debtLockedTitle), findsOneWidget);
      expect(find.text(l10n.debtLockedText), findsOneWidget);
    });
  });
}
