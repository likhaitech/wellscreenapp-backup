import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Copies the guardian's VERIFIED mobile number (Firebase Auth
/// user.phoneNumber, set by PhoneVerificationScreen) onto each of their
/// child profiles as `parentPhoneNumber`, so the child's phone knows where
/// to send backup SMS alerts.
///
/// Why: the child cannot read the guardian's private users/{uid} record
/// (Firestore rules), and the verified number was never stored there anyway.
/// The child may read its own child profile, and the rules do NOT let a
/// child write `parentPhoneNumber`, so a child cannot redirect alerts to
/// another number.
class ParentPhoneSyncService {
  ParentPhoneSyncService._();

  static const String field = 'parentPhoneNumber';

  /// The number the child phones should text: the verified number while
  /// the guardian has SMS backup alerts switched on, otherwise none.
  static String? numberForChildren({
    required String? verifiedPhone,
    required bool smsAlertsEnabled,
  }) => smsAlertsEnabled ? verifiedPhone : null;

  static String _enabledKey(String uid) => 'sms_alerts_enabled_$uid';

  /// Whether this guardian has SMS backup alerts on (on by default).
  static Future<bool> smsAlertsEnabled() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey(uid)) ?? true;
  }

  /// Turns SMS backup alerts on or off for all of this guardian's children.
  /// Off removes the number from the child profiles, so the child phones
  /// stop texting; on puts the verified number back. Returns true when the
  /// child profiles were updated (or already matched).
  static Future<bool> setSmsAlertsEnabled(bool enabled) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey(uid), enabled);
    return (await syncToChildProfiles()) >= 0;
  }

  /// Removes the verified mobile number from this guardian's account and
  /// from every child profile. Returns null on success, or a message.
  static Future<String?> removeVerifiedNumber() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'Please sign in again.';
    try {
      await user.unlink(PhoneAuthProvider.PROVIDER_ID);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        return 'For your security, sign out and sign in again, then remove the number.';
      }
      if (e.code != 'no-such-provider') {
        return 'Could not remove the number. Check your internet and try again.';
      }
    } catch (_) {
      return 'Could not remove the number. Check your internet and try again.';
    }
    await syncToChildProfiles();
    return null;
  }

  /// The number to store if the profile is out of date, or null if it
  /// already matches. An empty string means "remove the stored number".
  static String? numberToStore({
    required String? verifiedPhone,
    required Object? storedPhone,
  }) {
    final wanted = (verifiedPhone ?? '').trim();
    final current = (storedPhone ?? '').toString().trim();
    return wanted == current ? null : wanted;
  }

  /// Best effort; returns how many child profiles were updated, or -1 if
  /// the update failed (for example, no internet).
  static Future<int> syncToChildProfiles() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 0;

    try {
      await user.reload();
      final verified = numberForChildren(
        verifiedPhone: FirebaseAuth.instance.currentUser?.phoneNumber,
        smsAlertsEnabled: await smsAlertsEnabled(),
      );

      final profiles = await FirebaseFirestore.instance
          .collection('child_profiles')
          .where('parentId', isEqualTo: user.uid)
          .get();

      var updated = 0;
      for (final doc in profiles.docs) {
        final number = numberToStore(
          verifiedPhone: verified,
          storedPhone: doc.data()[field],
        );
        if (number == null) continue;
        await doc.reference.update({
          field: number.isEmpty ? FieldValue.delete() : number,
        });
        updated++;
      }
      return updated;
    } catch (_) {
      // Never break the dashboard or settings over this.
      return -1;
    }
  }
}
