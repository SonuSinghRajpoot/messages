package com.mysms.app

import com.mysms.app.update.Updater
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdaterVersionTest {
    @Test fun newerVersions() {
        assertTrue(Updater.isNewer("1.0.1", "1.0.0"))
        assertTrue(Updater.isNewer("v1.1", "1.0.9"))
        assertTrue(Updater.isNewer("2.0.0", "1.12.3"))
    }

    @Test fun sameOrOlder() {
        assertFalse(Updater.isNewer("1.0.0", "1.0.0"))
        assertFalse(Updater.isNewer("v1.0", "1.0.0"))
        assertFalse(Updater.isNewer("0.9.9", "1.0.0"))
        assertFalse(Updater.isNewer("1.0.0-beta", "1.0.0"))
    }
}
