package com.mysms.app

import android.os.Process
import android.os.SystemClock
import android.util.Log

/** Launch timing marks in logcat (tag MySmsPerf). Times only, never message content. */
object Perf {
    private const val TAG = "MySmsPerf"

    /** Wall-clock time the process started, so Dart and Kotlin marks share one clock. */
    val processStart: Long by lazy {
        System.currentTimeMillis() - (SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
    }

    fun mark(name: String) {
        Log.i(TAG, "${System.currentTimeMillis() - processStart} ms  $name")
    }

    inline fun <T> time(name: String, block: () -> T): T {
        val t = SystemClock.elapsedRealtime()
        return block().also { Log.i("MySmsPerf", "   $name took ${SystemClock.elapsedRealtime() - t} ms") }
    }
}
