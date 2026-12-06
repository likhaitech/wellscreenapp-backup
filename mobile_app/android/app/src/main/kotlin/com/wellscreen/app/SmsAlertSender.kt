package com.wellscreen.app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SmsManager
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Sends a backup SMS alert to the paired parent's phone number when the
 * accessibility service blocks a restricted app. This is a backup channel,
 * not a replacement for Firestore-based alerts - it works over the cellular
 * network alone, with no dependency on internet/auth, which is the whole
 * point of having it as a fallback.
 *
 * Rate-limited to once per package per [ALERT_COOLDOWN_MS] so repeatedly
 * opening the same blocked app doesn't spam the parent with SMS (and run up
 * carrier charges). Every send attempt's outcome (sent/failed,
 * delivered/undelivered) is recorded locally via [SmsSentReceiver] /
 * [SmsDeliveredReceiver] into `flutter.sms_alert_log_json`, which
 * child_home_screen.dart's syncUsageReport() pushes to Firestore so the
 * parent dashboard can show a real delivery success rate instead of a
 * fire-and-forget guess.
 *
 * NOT verified on a physical device - this sandbox has no Android runtime.
 * The SmsManager sent/delivered PendingIntent pattern here follows the
 * documented Android API contract, but needs a real on-device pass (with
 * and without a SIM/signal) before this can honestly be called "Done."
 */
object SmsAlertSender {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val PHONE_NUMBER_KEY = "flutter.parent_phone_number"
    private const val ACTIVE_PROFILE_KEY = "flutter.active_child_profile_id"
    private const val PROTECTION_SENT_KEY = "wellscreen_protection_sms_sent_json"
    private const val COOLDOWN_KEY = "wellscreen_sms_last_sent_json"
    private const val LOG_KEY = "flutter.sms_alert_log_json"
    private const val MAX_LOG_ENTRIES = 50
    private const val ALERT_COOLDOWN_MS = 24L * 60 * 60 * 1000 // once per app per day

    const val ACTION_SMS_SENT = "com.wellscreen.app.SMS_SENT"
    const val ACTION_SMS_DELIVERED = "com.wellscreen.app.SMS_DELIVERED"
    const val EXTRA_PACKAGE_NAME = "package_name"
    const val EXTRA_TRIGGERED_AT_MS = "triggered_at_ms"

    fun maybeSendRestrictedAppAlert(
        context: Context,
        blockedPackage: String,
        appLabel: String,
        triggeredAtMs: Long,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val phoneNumber = prefs.getString(PHONE_NUMBER_KEY, null)

        if (!SmsBackupAlert.shouldSend(
                phoneNumber,
                hasSmsPermission(context),
                isOnCooldown(prefs, blockedPackage),
            )
        ) return

        val message = SmsBackupAlert.restrictedAppMessage(appLabel)

        sendSms(context, prefs, phoneNumber!!, message, blockedPackage, triggeredAtMs) {
            markSent(prefs, blockedPackage)
        }
    }

    /**
     * Backup SMS when the child opens the turn-off screen for uninstall
     * protection ([ProtectionSmsAlert.KIND_ATTEMPT]) or turns it off
     * ([ProtectionSmsAlert.KIND_DISABLED]). At most 5 a day in total.
     */
    fun maybeSendProtectionAlert(context: Context, kind: String, triggeredAtMs: Long) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val phoneNumber = prefs.getString(PHONE_NUMBER_KEY, null)
        val paired = !prefs.getString(ACTIVE_PROFILE_KEY, null).isNullOrBlank()
        val now = System.currentTimeMillis()
        val sentTimes = protectionSentTimes(prefs)

        if (!ProtectionSmsAlert.shouldSend(
                phoneNumber, hasSmsPermission(context), paired, sentTimes, now,
            )
        ) return

        sendSms(
            context, prefs, phoneNumber!!, ProtectionSmsAlert.messageFor(kind),
            kind, triggeredAtMs,
        ) {
            val kept = ProtectionSmsAlert.recent(sentTimes, now) + now
            prefs.edit().putString(PROTECTION_SENT_KEY, JSONArray(kept).toString()).apply()
        }
    }

    private fun protectionSentTimes(prefs: SharedPreferences): List<Long> = try {
        val arr = JSONArray(prefs.getString(PROTECTION_SENT_KEY, "[]") ?: "[]")
        (0 until arr.length()).map { arr.optLong(it, 0L) }
    } catch (_: Exception) {
        emptyList()
    }

    /**
     * Sends [message] and records sent/delivered under [logKey].
     * [markAttempt] runs only once a send is actually going to be tried.
     */
    private fun sendSms(
        context: Context,
        prefs: SharedPreferences,
        phoneNumber: String,
        message: String,
        logKey: String,
        triggeredAtMs: Long,
        markAttempt: () -> Unit,
    ) {
        try {
            val smsManager = getSmsManager(context) ?: run {
                recordOutcome(context, logKey, "failed_no_manager", triggeredAtMs)
                return
            }

            val sentPI = PendingIntent.getBroadcast(
                context,
                logKey.hashCode(),
                // Explicit intent: the receivers are declared without an
                // intent filter, so an action-only broadcast never reached
                // them and no SMS result was ever logged for Reports.
                Intent(context, SmsSentReceiver::class.java).apply {
                    action = ACTION_SMS_SENT
                    putExtra(EXTRA_PACKAGE_NAME, logKey)
                    putExtra(EXTRA_TRIGGERED_AT_MS, triggeredAtMs)
                },
                pendingIntentFlags(),
            )

            val deliveredPI = PendingIntent.getBroadcast(
                context,
                logKey.hashCode() + 1,
                Intent(context, SmsDeliveredReceiver::class.java).apply {
                    action = ACTION_SMS_DELIVERED
                    putExtra(EXTRA_PACKAGE_NAME, logKey)
                    putExtra(EXTRA_TRIGGERED_AT_MS, triggeredAtMs)
                },
                pendingIntentFlags(),
            )

            // FIX: mark the cooldown only once a send is actually going to
            // be attempted, not unconditionally before the SmsManager
            // null-check above. On a device with no telephony/SIM (a
            // Wi-Fi-only tablet used as the monitored device - a real,
            // expected target per getInstalledApps' own notes), the old
            // order logged one visible "failed_no_manager" and then
            // silently swallowed every later block for the rest of the
            // cooldown period (and every day after) with no outcome
            // recorded at all - masking a permanent failure of this whole
            // backup channel as a one-time blip.
            markAttempt()

            // A text over one SMS (160 plain characters, or 70 when the app
            // name has emoji or non-Latin letters) is refused by
            // sendTextMessage on many phones, so longer texts go as parts.
            // Only the last part reports sent/delivered, so Reports still
            // counts one alert.
            val parts = smsManager.divideMessage(message)
            if (parts.size <= 1) {
                smsManager.sendTextMessage(phoneNumber, null, message, sentPI, deliveredPI)
            } else {
                val sentList = ArrayList<PendingIntent?>(parts.map { null })
                val deliveredList = ArrayList<PendingIntent?>(parts.map { null })
                sentList[parts.size - 1] = sentPI
                deliveredList[parts.size - 1] = deliveredPI
                smsManager.sendMultipartTextMessage(phoneNumber, null, parts, sentList, deliveredList)
            }
        } catch (_: Exception) {
            recordOutcome(context, logKey, "failed_exception", triggeredAtMs)
        }
    }

    private fun getSmsManager(context: Context): SmsManager? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(SmsManager::class.java)
        } else {
            @Suppress("DEPRECATION")
            SmsManager.getDefault()
        }
    }

    private fun pendingIntentFlags(): Int {
        // FIX: FLAG_UPDATE_CURRENT is required here, not optional - without
        // it, a PendingIntent.getBroadcast() call with a request code that
        // already has a live PendingIntent (same blockedPackage.hashCode(),
        // which repeats every time the same app is blocked again on a
        // later day - the 24h cooldown is designed to allow exactly that)
        // returns the EXISTING PendingIntent with its ORIGINAL extras,
        // silently discarding the new EXTRA_TRIGGERED_AT_MS. SmsSent/
        // DeliveredReceiver then compute responseTimeMs against a stale,
        // possibly days-old timestamp, corrupting the delivery-latency
        // numbers reports_screen.dart shows the parent.
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
    }

    private fun hasSmsPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            android.Manifest.permission.SEND_SMS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun isOnCooldown(prefs: SharedPreferences, packageName: String): Boolean {
        return try {
            val json = JSONObject(prefs.getString(COOLDOWN_KEY, "{}") ?: "{}")
            val lastSent = json.optLong(packageName, 0L)
            System.currentTimeMillis() - lastSent < ALERT_COOLDOWN_MS
        } catch (_: Exception) {
            false
        }
    }

    private fun markSent(prefs: SharedPreferences, packageName: String) {
        try {
            val json = JSONObject(prefs.getString(COOLDOWN_KEY, "{}") ?: "{}")
            json.put(packageName, System.currentTimeMillis())
            prefs.edit().putString(COOLDOWN_KEY, json.toString()).apply()
        } catch (_: Exception) {
            // Not critical if the cooldown record fails to save.
        }
    }

    fun recordOutcome(
        context: Context,
        packageName: String,
        outcome: String,
        triggeredAtMs: Long? = null,
    ) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val log = JSONArray(prefs.getString(LOG_KEY, "[]") ?: "[]")

            val now = System.currentTimeMillis()

            // FIX: "delivered"/"undelivered" is a follow-up report for the
            // SAME SMS a prior "sent" entry already recorded (SmsSentReceiver
            // fires first, SmsDeliveredReceiver second, when the carrier
            // supplies a delivery report) - update that entry in place
            // instead of appending a second one. Appending unconditionally
            // meant one successful, delivery-confirmed SMS produced two log
            // entries while a failed send produced one, so reports_screen.dart's
            // "X sent/delivered out of N attempts" summary double-counted
            // successes and inflated the apparent attempt count.
            if (outcome == "delivered" || outcome == "undelivered") {
                for (i in log.length() - 1 downTo 0) {
                    val existing = log.optJSONObject(i) ?: continue
                    if (existing.optString("packageName") == packageName &&
                        existing.optString("outcome") == "sent"
                    ) {
                        existing.put("outcome", outcome)
                        existing.put("timestampMs", now)
                        if (triggeredAtMs != null) {
                            existing.put("responseTimeMs", now - triggeredAtMs)
                        }
                        prefs.edit().putString(LOG_KEY, log.toString()).apply()
                        return
                    }
                }
            }

            val entry = JSONObject()
            entry.put("packageName", packageName)
            entry.put("outcome", outcome)
            if (triggeredAtMs != null) {
                entry.put("responseTimeMs", now - triggeredAtMs)
            }
            entry.put("timestampMs", now)
            log.put(entry)

            val trimmed = JSONArray()
            val start = maxOf(0, log.length() - MAX_LOG_ENTRIES)
            for (i in start until log.length()) {
                trimmed.put(log.get(i))
            }

            prefs.edit().putString(LOG_KEY, trimmed.toString()).apply()
        } catch (_: Exception) {
            // Best-effort logging only - never let this crash the caller.
        }
    }
}
