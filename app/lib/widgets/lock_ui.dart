import 'package:flutter/material.dart';
import 'package:notes_core/notes_core.dart';

import '../state/app_controller.dart';
import '../theme.dart';
import 'common.dart';

/// Ouvre le coffre des pages verrouillées si besoin (empreinte, puis code).
/// Renvoie true si le coffre est ouvert à la fin.
Future<bool> ensureVaultOpen(BuildContext context, {bool creating = false}) async {
  final app = AppScope.read(context);
  if (app.vaultOpen) return true;
  if (app.biometricUnlock && await app.unlockWithBiometrics()) return true;
  if (!context.mounted) return false;
  final firstTime = !(app.repo?.hasLockedPages ?? false);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => _CodeDialog(setup: creating && firstTime),
  );
  return ok ?? false;
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.setup});
  final bool setup;
  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _remember = false;
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).biometricAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _code.text;
    if (code.length < 4) {
      setState(() => _error = 'Au moins 4 caractères.');
      return;
    }
    if (widget.setup && code != _confirm.text) {
      setState(() => _error = 'Les deux codes ne correspondent pas.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final app = AppScope.read(context);
    try {
      await app.unlockVault(code);
      if (_remember) await app.setBiometricUnlock(true, code: code);
      if (mounted) Navigator.of(context).pop(true);
    } on LockError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    return AlertDialog(
      title: Text(widget.setup ? 'Choisir un code' : 'Pages verrouillées'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.setup)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Ce code chiffre vos pages verrouillées. Utilisez le même sur tous vos appareils. '
                'S\'il est oublié, ces pages ne pourront plus être ouvertes : personne ne peut le retrouver.',
                style: TextStyle(color: nn.mid, fontSize: 13, height: 1.4),
              ),
            ),
          TextField(
            key: const ValueKey('lock-code'),
            controller: _code,
            autofocus: true,
            obscureText: true,
            enabled: !_busy,
            keyboardType: TextInputType.visiblePassword,
            decoration: const InputDecoration(hintText: 'Code (4 caractères ou plus)'),
            onSubmitted: (_) => widget.setup ? null : _submit(),
          ),
          if (widget.setup) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('lock-code-confirm'),
              controller: _confirm,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(hintText: 'Confirmer le code'),
              onSubmitted: (_) => _submit(),
            ),
          ],
          if (_bioAvailable && !AppScope.read(context).biometricUnlock)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _remember,
              onChanged: _busy ? null : (v) => setState(() => _remember = v ?? false),
              title: const Text('Ouvrir ensuite avec l\'empreinte / le visage', style: TextStyle(fontSize: 13.5)),
            ),
          if (_busy) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(color: NColors.red),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: redText(context), fontSize: 13)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('lock-open'),
          style: FilledButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white),
          onPressed: _busy ? null : _submit,
          child: Text(widget.setup ? 'Valider' : 'Ouvrir'),
        ),
      ],
    );
  }
}

/// Affichée à la place du contenu d'une page verrouillée fermée.
class LockedPageView extends StatelessWidget {
  const LockedPageView({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final nn = context.nn;
    final otherCode = app.vaultOpen; // coffre ouvert mais page toujours fermée
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (onBack != null)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 0, 0),
            child: IconButton(tooltip: 'Retour', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
          ),
        ),
      Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const DotMatrixIcon(),
              const SizedBox(height: 18),
              const Icon(Icons.lock_outline_rounded, size: 40, color: NColors.red),
              const SizedBox(height: 14),
              const Text('Page verrouillée', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                otherCode
                    ? 'Cette page a été verrouillée avec un autre code.'
                    : 'Son titre et son contenu sont chiffrés sur cet appareil.',
                textAlign: TextAlign.center,
                style: TextStyle(color: nn.mid),
              ),
              const SizedBox(height: 22),
              if (!otherCode)
                FilledButton.icon(
                  key: const ValueKey('unlock-page'),
                  style: FilledButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white),
                  onPressed: () => ensureVaultOpen(context),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Déverrouiller'),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Petit motif de points (style Nothing) au-dessus du cadenas.
class DotMatrixIcon extends StatelessWidget {
  const DotMatrixIcon({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.nn.mid.withValues(alpha: 0.5);
    return SizedBox(
      width: 60,
      height: 12,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (var i = 0; i < 7; i++) Container(width: 4, height: 4, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
      ]),
    );
  }
}
