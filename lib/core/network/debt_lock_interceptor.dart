import 'package:dio/dio.dart';

import 'debt_lock.dart';

/// Reads the «In Debt» lock off every response — see [DebtLock].
///
/// The client's `validateStatus` lets every status below 500 through as a
/// normal response, so a `403` lands in [onResponse], not [onError]; both are
/// handled anyway. A response that says nothing about the lock (the login,
/// a staff account, an old server) leaves it as it is.
class DebtLockInterceptor extends Interceptor {
  final DebtLockController controller;

  DebtLockInterceptor(this.controller);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // A new session starts clean: a lock belongs to the account that got it.
    final path = options.path;
    if (path.endsWith('/login') || path.endsWith('/logout')) {
      controller.clear();
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    read(response.statusCode, response.data);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final response = err.response;
    if (response != null) read(response.statusCode, response.data);
    handler.next(err);
  }

  /// Applies one response body to [controller].
  void read(int? status, dynamic data) {
    if (status == 401) {
      controller.clear();
      return;
    }
    if (data is! Map) return;

    if (data['locked_reason'] == 'debt') {
      final flag = data['debt_lock'];
      controller.lock(DebtLock.fromJson(flag is Map ? flag : data));
      return;
    }

    final flag = data['debt_lock'];
    if (flag is! Map) return;
    if (flag['locked'] == true) {
      controller.lock(DebtLock.fromJson(flag));
    } else if (flag['locked'] == false) {
      controller.clear();
    }
  }
}
