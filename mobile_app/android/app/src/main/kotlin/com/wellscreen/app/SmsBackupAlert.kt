package com.wellscreen.app

/**
 * The SMS backup alert's rules, kept pure for unit tests. The text goes to
 * the guardian's verified number, which Flutter stores on the child phone,
 * and needs no internet (it is sent over the mobile network).
 */
internal object SmsBackupAlert {
    /** Longest app name put in the text, so the SMS stays one message. */
    const val MAX_LABEL_CHARS = 30

    fun restrictedAppMessage(appLabel: String): String =
        "WellScreen alert: Your child tried to open ${shortLabel(appLabel)}, " +
            "which you blocked. WellScreen kept it closed. " +
            "See Reports in the WellScreen app."

    /** Trims the app name and cuts very long names so the text stays short. */
    fun shortLabel(appLabel: String): String {
        val clean = appLabel.trim().replace(Regex("\\s+"), " ").ifEmpty { "a blocked app" }
        return if (clean.length <= MAX_LABEL_CHARS) clean
        else clean.take(MAX_LABEL_CHARS - 3).trimEnd() + "..."
    }

    /** Send only with a number, the SMS permission, and once per app per day. */
    fun shouldSend(phoneNumber: String?, hasPermission: Boolean, onCooldown: Boolean): Boolean =
        !phoneNumber.isNullOrBlank() && hasPermission && !onCooldown
}

/**
 * SMS sent when the child tries to turn off, or turns off, uninstall
 * protection (Device Admin). Works without internet, so the guardian still
 * hears about it if the child goes offline before uninstalling. At most
 * [MAX_PER_DAY] texts in any 24 hours, shared by both kinds.
 */
internal object ProtectionSmsAlert {
    const val MAX_PER_DAY = 5
    const val DAY_MS = 24L * 60 * 60 * 1000

    /** Log keys; Reports shows them with friendly names. */
    const val KIND_ATTEMPT = "wellscreen.uninstall_protection_attempt"
    const val KIND_DISABLED = "wellscreen.uninstall_protection_off"

    const val ATTEMPT_MESSAGE =
        "WellScreen alert: Your child opened the screen to turn off " +
            "uninstall protection. Please check on your child's phone."

    const val DISABLED_MESSAGE =
        "WellScreen alert: Uninstall protection was turned off on your " +
            "child's phone. WellScreen can now be uninstalled. " +
            "Please check on your child's phone."

    fun messageFor(kind: String): String =
        if (kind == KIND_DISABLED) DISABLED_MESSAGE else ATTEMPT_MESSAGE

    /** Send times still inside the last 24 hours. */
    fun recent(sentTimes: List<Long>, now: Long): List<Long> =
        sentTimes.filter { it in (now - DAY_MS + 1)..now }

    /** Needs a number, the SMS permission, a paired phone, and fewer than 5 today. */
    fun shouldSend(
        phoneNumber: String?,
        hasPermission: Boolean,
        paired: Boolean,
        sentTimes: List<Long>,
        now: Long,
    ): Boolean =
        !phoneNumber.isNullOrBlank() && hasPermission && paired &&
            recent(sentTimes, now).size < MAX_PER_DAY
}

/** Alerts the child phone sends when protection is switched off. */
internal object ProtectionAlertText {
    const val DEVICE_ADMIN_TITLE = "WellScreen uninstall protection disabled"
    const val DEVICE_ADMIN_BODY = "Device Admin protection has been disabled on your child's device."
}
