package com.wellscreen.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProtectionSmsAlertTest {
    private val number = "+639171234567"
    private val now = 10L * ProtectionSmsAlert.DAY_MS

    @Test
    fun sendsUpToFiveTextsInADay() {
        val sent = mutableListOf<Long>()
        repeat(5) {
            assertTrue(ProtectionSmsAlert.shouldSend(number, true, true, sent, now))
            sent += now - it
        }
        assertFalse(ProtectionSmsAlert.shouldSend(number, true, true, sent, now))
    }

    @Test
    fun textsOlderThanADayDoNotCount() {
        val old = List(5) { now - ProtectionSmsAlert.DAY_MS - it }
        assertTrue(ProtectionSmsAlert.shouldSend(number, true, true, old, now))
        assertEquals(0, ProtectionSmsAlert.recent(old, now).size)
    }

    @Test
    fun needsNumberPermissionAndPairing() {
        assertFalse(ProtectionSmsAlert.shouldSend(null, true, true, emptyList(), now))
        assertFalse(ProtectionSmsAlert.shouldSend(" ", true, true, emptyList(), now))
        assertFalse(ProtectionSmsAlert.shouldSend(number, false, true, emptyList(), now))
        assertFalse(ProtectionSmsAlert.shouldSend(number, true, false, emptyList(), now))
    }

    @Test
    fun messagesFitInOneSms() {
        val attempt = ProtectionSmsAlert.messageFor(ProtectionSmsAlert.KIND_ATTEMPT)
        val off = ProtectionSmsAlert.messageFor(ProtectionSmsAlert.KIND_DISABLED)
        assertTrue(attempt.contains("turn off uninstall protection"))
        assertTrue(off.contains("Uninstall protection was turned off"))
        assertTrue(attempt.length <= 160 && off.length <= 160)
    }

    @Test
    fun blockedAppTextCutsLongNames() {
        val text = SmsBackupAlert.restrictedAppMessage("  A Very Long Game Name That Goes On And On  ")
        assertTrue(text.contains("A Very Long Game Name That..."))
        assertTrue(text.length <= 160)
        assertTrue(SmsBackupAlert.restrictedAppMessage("").contains("open a blocked app"))
    }
}
