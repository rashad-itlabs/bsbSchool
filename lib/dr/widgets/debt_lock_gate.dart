import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/network/debt_lock.dart';
import '../../features/auth/domain/entities/child_account.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../theme/dr_colors.dart';
import 'dr_widgets.dart';

/// «In Debt»: while the school has the box ticked for the student on screen,
/// nothing of the app is shown — a full screen takes the place of the home
/// shell (the same rule as the web cabinet, `InDebtGate` on the site).
///
/// What stays: switching to another child (a sibling without debt opens the
/// app again), a refresh, and logging out. The tuition tab is still under
/// construction in the app, so the screen points parents to the web cabinet,
/// where the tuition page stays open for a locked child.
///
/// The lock comes from [DebtLockController], fed by `DebtLockInterceptor`
/// from every API response; the 5-second status poll (`/selectChild`) keeps it
/// current, so clearing the box on the site opens the app by itself.
class DebtLockGate extends StatefulWidget {
  final Widget child;

  /// Tests pass their own; the app uses [DebtLockController.instance].
  final DebtLockController? controller;

  const DebtLockGate({super.key, required this.child, this.controller});

  @override
  State<DebtLockGate> createState() => _DebtLockGateState();
}

class _DebtLockGateState extends State<DebtLockGate> {
  late final DebtLockController _lock =
      widget.controller ?? DebtLockController.instance;

  /// Read in [initState], not lazily: a lazy initializer would first run inside
  /// [_changed], after the lock has already arrived, and the transition that
  /// closes the open pages would never be seen.
  bool _wasLocked = false;

  @override
  void initState() {
    super.initState();
    _wasLocked = _lock.isLocked;
    _lock.addListener(_changed);
  }

  @override
  void dispose() {
    _lock.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final locked = _lock.isLocked;
    if (locked && !_wasLocked) {
      // The gate covers the home shell only; a homework, a sheet or a dialog
      // pushed on top would stay visible — close them.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      });
    }
    _wasLocked = locked;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lock = _lock.current;
    if (lock == null) return widget.child;
    return PopScope(canPop: false, child: _DebtLockedScreen(lock: lock));
  }
}

class _DebtLockedScreen extends StatefulWidget {
  final DebtLock lock;

  const _DebtLockedScreen({required this.lock});

  @override
  State<_DebtLockedScreen> createState() => _DebtLockedScreenState();
}

class _DebtLockedScreenState extends State<_DebtLockedScreen> {
  bool _refreshing = false;

  /// Asks the server again through the status poll's own call; the answer's
  /// `debt_lock` opens the app if the box has been cleared.
  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    context.read<AuthBloc>().add(const AuthUserReloadRequested());
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _refreshing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final auth = context.watch<AuthBloc>().state;
    final isParent = auth.user?.isParent ?? false;
    final currentId = auth.activeChild?.childId;
    final others = auth.children
        .where((c) => c.childId != null && c.childId != currentId)
        .toList();
    final title =
        widget.lock.title.isNotEmpty ? widget.lock.title : l10n.debtLockedTitle;
    final note =
        widget.lock.note.isNotEmpty ? widget.lock.note : l10n.debtLockedText;
    final name = auth.activeChildName;

    return Scaffold(
      backgroundColor: context.dr.bgDark,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: context.dr.bgSurface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: DrColors.orange.withValues(alpha: 0.15),
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      size: 32,
                      color: DrColors.orange,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.dr.textMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    note,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.dr.textMuted, height: 1.45),
                  ),
                  if (isParent) ...[
                    const SizedBox(height: 10),
                    Text(
                      l10n.debtLockedWebHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.dr.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  DrPrimaryButton(
                    label: l10n.debtLockedRefresh,
                    loading: _refreshing,
                    onTap: _refresh,
                  ),
                  if (isParent && others.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Text(
                      l10n.debtLockedSwitch,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.dr.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final other in others)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SwitchTile(
                          child: other,
                          busy: auth.isSwitchingChild,
                        ),
                      ),
                  ],
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context
                        .read<AuthBloc>()
                        .add(const AuthLogoutRequested()),
                    child: Text(
                      l10n.settingsLogout,
                      style: TextStyle(color: context.dr.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final ChildAccount child;
  final bool busy;

  const _SwitchTile({required this.child, required this.busy});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy
          ? null
          : () => context.read<AuthBloc>().add(AuthChildSelected(child.childId!)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.dr.accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.dr.accentSoft,
              ),
              child: Icon(
                Icons.swap_horiz_rounded,
                size: 20,
                color: context.dr.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                child.fullName,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (busy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(Icons.chevron_right, size: 18, color: context.dr.textMuted),
          ],
        ),
      ),
    );
  }
}
