package com.mysms.app

import android.app.Application
import android.content.Context
import android.Manifest
import android.content.pm.PackageManager
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.launch

@OptIn(FlowPreview::class)
class MySmsApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        Perf.mark("app onCreate")
        container = AppContainer(this)
        container.notifier.createChannels()
        container.settings.applyNightMode()
        container.appScope.launch {
            container.recycleBin.purgeExpired()
            container.bills.refreshReminders()
            if (canReadSms()) runCatching { container.purgeOldOtps() }
            if (canReadSms()) runCatching { container.purgeMissedCallAlerts() }
        }
        // Keep the search index current (SPEC.md §12).
        container.appScope.launch {
            container.sms.changes().debounce(2_000).collect {
                if (canReadSms()) runCatching { container.search.sync() }
            }
        }
    }
}

fun Context.canReadSms() = checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

val Context.container: AppContainer get() = (applicationContext as MySmsApp).container
