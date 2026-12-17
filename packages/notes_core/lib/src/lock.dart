import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Chiffrement des pages verrouillées.
///
/// * Clé : PBKDF2-HMAC-SHA256 (code de l'utilisateur + sel aléatoire de
///   16 octets, [kLockIterations] itérations), 32 octets.
/// * Chiffrement : AES-256-GCM (authentifié), nonce aléatoire de 12 octets
///   renouvelé à chaque enregistrement.
/// * Enveloppe enregistrée dans la note (champ `locked`) :
///   `{v: 1, kdf: 'pbkdf2-sha256', it, salt, nonce, ct}` (base64).
///
/// Le code n'est jamais enregistré en clair : seule la clé dérivée reste en
/// mémoire tant que le coffre est ouvert ([LockVault.lock] l'efface).
const kLockIterations = 150000;

class LockError implements Exception {
  LockError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// PBKDF2-HMAC-SHA256 (RFC 8018), une seule sortie de 32 octets.
List<int> pbkdf2Sha256(List<int> password, List<int> salt, int iterations) {
  final hmac = c.Hmac(c.sha256, password);
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// Dérivation hors du fil principal (l'interface ne se fige pas).
Future<List<int>> deriveLockKey(String code, List<int> salt, int iterations) {
  final pw = utf8.encode(code);
  final s = List<int>.from(salt);
  return Isolate.run(() => pbkdf2Sha256(pw, s, iterations));
}

final _aes = DartAesGcm(secretKeyLength: 32);
final _rand = Random.secure();

List<int> randomBytes(int n) => List<int>.generate(n, (_) => _rand.nextInt(256));

Map<String, dynamic> sealPayload(Map<String, dynamic> payload, List<int> key, List<int> salt, {int iterations = kLockIterations}) {
  final nonce = randomBytes(12);
  final box = _aes.encryptSync(utf8.encode(jsonEncode(payload)), secretKeyData: SecretKeyData(key), nonce: nonce);
  return {
    'v': 1,
    'kdf': 'pbkdf2-sha256',
    'it': iterations,
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'ct': base64Encode([...box.cipherText, ...box.mac.bytes]),
  };
}

/// Déchiffre ; lève [SecretBoxAuthenticationError] si la clé est mauvaise ou
/// si l'enveloppe a été altérée.
Map<String, dynamic> openPayload(Map<String, dynamic> env, List<int> key) {
  final all = base64Decode(env['ct'].toString());
  if (all.length < 16) throw LockError('Enveloppe invalide');
  final box = SecretBox(
    all.sublist(0, all.length - 16),
    nonce: base64Decode(env['nonce'].toString()),
    mac: Mac(all.sublist(all.length - 16)),
  );
  final clear = _aes.decryptSync(box, secretKeyData: SecretKeyData(key));
  return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
}

/// Coffre des pages verrouillées : garde en mémoire les clés dérivées du code
/// tant qu'il est ouvert.
class LockVault {
  LockVault();

  final Map<String, List<int>> _keys = {}; // sel (base64) → clé
  String? _code;
  List<int>? _ownSalt;

  /// Change à chaque ouverture ou fermeture (pour rafraîchir l'interface).
  int generation = 0;

  bool get isOpen => _code != null && _ownSalt != null;

  /// Sel propre à cet appareil pour les nouveaux chiffrements.
  List<int>? get ownSalt => _ownSalt;

  /// Ouvre le coffre. [envelopes] : enveloppes existantes. Si au moins une
  /// existe, le code doit en déchiffrer une (sinon [LockError]). Les clés de
  /// tous les sels présents sont préparées pour un déchiffrement immédiat.
  Future<void> open(String code, {required List<int> ownSalt, Iterable<Map<String, dynamic>> envelopes = const []}) async {
    if (code.length < 4) throw LockError('Le code doit faire au moins 4 caractères.');
    final bySalt = <String, Map<String, dynamic>>{};
    for (final e in envelopes) {
      final s = e['salt']?.toString();
      if (s != null) bySalt.putIfAbsent(s, () => e);
    }
    final keys = <String, List<int>>{};
    var verified = bySalt.isEmpty;
    for (final entry in bySalt.entries) {
      final it = (entry.value['it'] as num?)?.toInt() ?? kLockIterations;
      final k = await deriveLockKey(code, base64Decode(entry.key), it);
      try {
        openPayload(entry.value, k);
        keys[entry.key] = k;
        verified = true;
      } catch (_) {
        // Page verrouillée avec un autre code : reste fermée.
      }
    }
    if (!verified) throw LockError('Code incorrect.');
    final own = base64Encode(ownSalt);
    keys[own] ??= await deriveLockKey(code, ownSalt, kLockIterations);
    _keys
      ..clear()
      ..addAll(keys);
    _code = code;
    _ownSalt = List<int>.from(ownSalt);
    generation++;
  }

  /// Prépare la clé d'un sel apparu depuis l'ouverture (page reçue d'un autre appareil).
  Future<bool> addSalt(Map<String, dynamic> env) async {
    final code = _code;
    final s = env['salt']?.toString();
    if (code == null || s == null || _keys.containsKey(s)) return false;
    final k = await deriveLockKey(code, base64Decode(s), (env['it'] as num?)?.toInt() ?? kLockIterations);
    try {
      openPayload(env, k);
    } catch (_) {
      return false;
    }
    _keys[s] = k;
    generation++;
    return true;
  }

  bool canOpen(Map<String, dynamic> env) => _keys.containsKey(env['salt']?.toString());

  Map<String, dynamic>? tryOpen(Map<String, dynamic> env) {
    final k = _keys[env['salt']?.toString()];
    if (k == null) return null;
    try {
      return openPayload(env, k);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> seal(Map<String, dynamic> payload) {
    final salt = _ownSalt;
    final k = salt == null ? null : _keys[base64Encode(salt)];
    if (k == null || salt == null) throw LockError('Coffre fermé : impossible de chiffrer.');
    return sealPayload(payload, k, salt);
  }

  /// Ferme le coffre : les clés sont effacées de la mémoire.
  void lock() {
    for (final k in _keys.values) {
      if (k is Uint8List) k.fillRange(0, k.length, 0);
    }
    _keys.clear();
    _code = null;
    _ownSalt = null;
    generation++;
  }
}
