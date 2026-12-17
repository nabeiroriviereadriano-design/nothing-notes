import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:notes_core/notes_core.dart';
import 'package:timezone/timezone.dart' as tz;

/// Rappels des tâches : notifications programmées par le système (Android,
/// Windows), qui s'affichent même application fermée.
///
/// Chaque appareil programme lui-même les rappels des tâches synchronisées.
/// Le texte d'une tâche d'une page verrouillée n'apparaît jamais dans la
/// notification.
class ReminderService {
  ReminderService._();
  static final instance = ReminderService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool get supported => Platform.isAndroid || Platform.isWindows;

  /// Page à ouvrir quand on touche une notification.
  final opened = ValueNotifier<String?>(null);

  /// Rappels connus des pages verrouillées fermées (gardés tels quels : on ne
  /// peut pas relire leurs tâches tant que le coffre est fermé).
  final Map<String, Set<int>> _sealedIds = {};
  final Set<int> _scheduled = {};

  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          windows: WindowsInitializationSettings(
            appName: 'Nothing Notes',
            appUserModelId: 'NothingNotes.NothingNotes',
            guid: '6f1d2c7e-3b0a-4d9e-9c55-8a7e2f41b3d1',
          ),
        ),
        onDidReceiveNotificationResponse: (r) => opened.value = r.payload,
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) opened.value = launch!.notificationResponse?.payload;
      _ready = true;
    } catch (e) {
      debugPrint('Rappels indisponibles : $e');
    }
  }

  /// Android 13+ : demande l'autorisation d'afficher des notifications.
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  static int idFor(String blockId) => blockId.hashCode & 0x7fffffff;

  /// Reprogramme tous les rappels à venir à partir des pages.
  bool _seeded = false;

  Future<void> resync(NotesRepository repo, {bool enabled = true}) async {
    if (!_ready) return;
    if (!_seeded) {
      // Rappels déjà programmés (lancements précédents) : on les retrouve
      // par leur page, pour garder ceux des pages verrouillées fermées.
      _seeded = true;
      try {
        for (final r in await _plugin.pendingNotificationRequests()) {
          _scheduled.add(r.id);
          final noteId = r.payload;
          if (noteId != null && (repo.note(noteId)?.sealed ?? false)) {
            _sealedIds.putIfAbsent(noteId, () => {}).add(r.id);
          }
        }
      } catch (_) {}
    }
    final now = DateTime.now();
    final wanted = <int, (DateTime, String, String, String)>{};
    final sealedNow = <String>{};
    if (enabled) {
      for (final n in repo.allNotes()) {
        if (n.trashed || n.isTemplate) continue;
        if (n.sealed) {
          sealedNow.add(n.id);
          continue;
        }
        for (final b in n.blocks) {
          final t = b.type == BlockType.todo ? b.task : null;
          final at = t?.remind;
          if (t == null || at == null || t.status == TaskStatus.done || !at.isAfter(now)) continue;
          final title = n.isLocked ? 'Rappel' : (stripInlineMarkers(b.text).trim().isEmpty ? 'Tâche' : stripInlineMarkers(b.text).trim());
          final body = n.isLocked ? 'Une tâche d\'une page verrouillée' : (n.title.isEmpty ? 'Sans titre' : n.title);
          wanted[idFor(b.id)] = (at, title, body, n.id);
        }
      }
    }
    // Pages fermées : on garde leurs rappels déjà programmés.
    final keep = <int>{for (final id in sealedNow) ...?_sealedIds[id]};
    _sealedIds.removeWhere((k, _) => !sealedNow.contains(k));
    for (final id in [..._scheduled]) {
      if (!wanted.containsKey(id) && !keep.contains(id)) {
        await _plugin.cancel(id);
        _scheduled.remove(id);
      }
    }
    for (final e in wanted.entries) {
      final (at, title, body, noteId) = e.value;
      try {
        await _plugin.zonedSchedule(
          e.key,
          title,
          body,
          tz.TZDateTime.from(at.toUtc(), tz.UTC),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'rappels',
              'Rappels',
              channelDescription: 'Rappels des tâches de Nothing Notes',
              importance: Importance.high,
              priority: Priority.high,
              color: Color(0xFFE60012),
            ),
            windows: WindowsNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: noteId,
        );
        _scheduled.add(e.key);
        final note = repo.note(noteId);
        if (note != null && note.isLocked) _sealedIds.putIfAbsent(noteId, () => {}).add(e.key);
      } catch (err) {
        debugPrint('Rappel non programmé : $err');
      }
    }
  }
}
