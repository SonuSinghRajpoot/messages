package com.mysms.app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import com.mysms.app.bridge.Bridge
import com.mysms.app.bridge.isDefaultSmsApp
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.launch

/** Hosts the Flutter UI; the Kotlin engine does SMS, notifications and reminders. */
class MainActivity : FlutterActivity() {
    private var bridge: Bridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Perf.mark("flutter engine configured")
        bridge = Bridge(this, container, flutterEngine.dartExecutor.binaryMessenger)
        handleIntent(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bridge?.dispose()
        bridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Perf.mark("activity onCreate")
    }

    override fun onResume() {
        super.onResume()
        resyncKeyboardInsets()
        // First bill scan (SPEC.md §16), once MySMS can read messages. Runs in the background.
        val app = container
        if (isDefaultSmsApp() && !app.settings.billScanDone) {
            app.appScope.launch { runCatching { app.bills.initialScan() } }
        } else if (isDefaultSmsApp()) {
            app.appScope.launch {
                runCatching { app.bills.backfillAmounts() }
                runCatching { app.bills.backfillAccountRefs() }
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            if (keyboardPending) showKeyboardSoon() else resyncKeyboardInsets()
        }
    }

    /** Set when Flutter asks for the keyboard before the window has focus back. */
    private var keyboardPending = false

    /**
     * Reopens the keyboard (you were typing when you left). Android hides the keyboard as the
     * window regains focus, so a request sent at that moment is cancelled: wait for focus, then
     * a short beat, then ask.
     */
    fun showKeyboard() {
        if (window.decorView.hasWindowFocus()) showKeyboardSoon() else keyboardPending = true
    }

    private fun showKeyboardSoon() {
        keyboardPending = false
        val root = window.decorView
        // Next loop turn: after Android's own "hide on focus" has run. Retry once if that was late.
        root.post { showKeyboardInPlace() }
        for (delay in longArrayOf(40L, 150L)) {
            root.postDelayed({
                val view = findFlutterView(root) ?: return@postDelayed
                if (view.rootWindowInsets?.isVisible(android.view.WindowInsets.Type.ime()) != true) showKeyboardInPlace()
            }, delay)
        }
    }

    /**
     * Puts the keyboard straight into its open position, with no slide-up, so returning to a chat
     * looks like the moment you left it rather than the keyboard opening again.
     */
    private fun showKeyboardInPlace() {
        val view = findFlutterView(window.decorView) ?: return
        if (!view.hasWindowFocus()) return
        val controller = view.windowInsetsController ?: return
        val ime = android.view.WindowInsets.Type.ime()
        try {
            controller.controlWindowInsetsAnimation(
                ime, 0, android.view.animation.LinearInterpolator(), null,
                object : android.view.WindowInsetsAnimationControlListener {
                    override fun onReady(c: android.view.WindowInsetsAnimationController, types: Int) {
                        c.setInsetsAndAlpha(c.shownStateInsets, 1f, 1f)
                        c.finish(true)
                    }
                    override fun onFinished(c: android.view.WindowInsetsAnimationController) {}
                    override fun onCancelled(c: android.view.WindowInsetsAnimationController?) {
                        // Android refused direct control (e.g. not ready yet): fall back to a normal open.
                        if (view.rootWindowInsets?.isVisible(ime) != true) controller.show(ime)
                    }
                },
            )
        } catch (e: Exception) {
            controller.show(ime)
        }
    }

    /**
     * Flutter holds back keyboard-size updates while the keyboard animates and waits for the
     * animation's end. If the app is left mid-animation (typing, then Home), that end never comes,
     * and Flutter keeps the old keyboard height. On return, if the keyboard is closed, tell Flutter:
     * it either reopens the keyboard (you were typing) or slides the space closed, then calls
     * [applyRealInsets].
     */
    private fun resyncKeyboardInsets() {
        val root = window.decorView
        root.post {
            val insets = findFlutterView(root)?.rootWindowInsets ?: return@post
            if (!insets.isVisible(android.view.WindowInsets.Type.ime())) bridge?.emit("keyboardClosed")
        }
    }

    /** Hands Flutter Android's real insets if the keyboard is closed. Returns whether it is open. */
    fun applyRealInsets(): Boolean {
        val view = findFlutterView(window.decorView) ?: return false
        val insets = view.rootWindowInsets ?: return false
        val open = insets.isVisible(android.view.WindowInsets.Type.ime())
        if (!open) view.onApplyWindowInsets(insets)
        return open
    }

    private fun findFlutterView(v: android.view.View): io.flutter.embedding.android.FlutterView? {
        if (v is io.flutter.embedding.android.FlutterView) return v
        if (v is android.view.ViewGroup) {
            for (i in 0 until v.childCount) findFlutterView(v.getChildAt(i))?.let { return it }
        }
        return null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == Bridge.REQ_ROLE) bridge?.onRoleResult()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == Bridge.REQ_PERMISSION) {
            bridge?.onPermissionResult(grantResults.isNotEmpty() && grantResults.all { it == android.content.pm.PackageManager.PERMISSION_GRANTED })
        }
    }

    private fun handleIntent(intent: Intent?) {
        intent ?: return
        val data = intent.data
        val request: Map<String, Any?>? = when {
            intent.action == ACTION_OPEN_BILLS -> mapOf("route" to "bills")
            intent.action == ACTION_OPEN_THREAD ->
                intent.getLongExtra(EXTRA_THREAD_ID, -1L).takeIf { it >= 0 }?.let { mapOf("route" to "thread", "threadId" to it) }
            data != null && data.scheme in SMS_SCHEMES -> {
                val address = Uri.decode(data.schemeSpecificPart.substringBefore('?')).trim()
                val body = intent.getStringExtra("sms_body")
                    ?: intent.getStringExtra(Intent.EXTRA_TEXT)
                    ?: data.schemeSpecificPart.substringAfter("body=", "").let(Uri::decode).takeIf { it.isNotEmpty() }
                if (address.isNotEmpty()) mapOf("route" to "compose", "address" to address, "body" to body.orEmpty())
                else mapOf("route" to "newchat", "body" to body.orEmpty())
            }
            intent.action == Intent.ACTION_SEND && intent.type == "text/plain" ->
                mapOf("route" to "newchat", "body" to intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty())
            else -> null
        }
        if (request != null) {
            bridge?.navigate(request)
            // Handled: don't replay it on configuration changes.
            intent.action = Intent.ACTION_MAIN
            intent.data = null
        }
    }

    companion object {
        const val ACTION_OPEN_THREAD = "com.mysms.app.OPEN_THREAD"
        const val ACTION_OPEN_BILLS = "com.mysms.app.OPEN_BILLS"
        const val EXTRA_THREAD_ID = "thread_id"
        private val SMS_SCHEMES = setOf("sms", "smsto", "mms", "mmsto")
    }
}
