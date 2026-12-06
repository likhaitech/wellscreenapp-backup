package com.wellscreen.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Regression test: the SMS sent/delivered results must be addressed to
 * SmsSentReceiver and SmsDeliveredReceiver directly. Both receivers are
 * declared in the manifest without an intent filter, so an action-only
 * broadcast reaches neither of them; the SMS still goes out, but no result
 * is logged and Reports > Alerts > SMS Backup Alerts stays empty.
 */
class SmsResultReportTest {
    private fun source(): String {
        val candidates = listOf(
            "src/main/kotlin/com/wellscreen/app/SmsAlertSender.kt",
            "app/src/main/kotlin/com/wellscreen/app/SmsAlertSender.kt",
            "android/app/src/main/kotlin/com/wellscreen/app/SmsAlertSender.kt",
        )
        val file = candidates.map { File(it) }.firstOrNull { it.exists() }
            ?: error("SmsAlertSender.kt not found from ${File(".").absolutePath}")
        return file.readText()
    }

    @Test
    fun sentAndDeliveredResultsAreSentToTheReceiversDirectly() {
        val code = source()
        assertTrue(code.contains("Intent(context, SmsSentReceiver::class.java)"))
        assertTrue(code.contains("Intent(context, SmsDeliveredReceiver::class.java)"))
        assertFalse(code.contains("Intent(ACTION_SMS_SENT)"))
        assertFalse(code.contains("Intent(ACTION_SMS_DELIVERED)"))
    }
}
