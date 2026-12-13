package com.mysms.app.update

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * App updates from the project's GitHub Releases. The only network use in the app: it reads the
 * latest release's version and downloads its APK. Nothing about the user or their messages is sent.
 *
 * A download is installed only if it is this app (same package), a newer version, and signed with
 * the same key as the installed app; Android's installer then asks the user to confirm.
 */
class Updater(private val context: Context) {

    data class Release(
        val version: String,
        val notes: String,
        val pageUrl: String,
        val apkUrl: String?,
        val apkSize: Long,
        val publishedAt: String?,
    )

    val currentVersion: String
        get() = context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "0"

    /** The latest published release, or null when there is none yet. Throws on network errors. */
    fun latest(): Release? {
        val conn = (URL(LATEST).openConnection() as HttpURLConnection).apply {
            connectTimeout = 10_000
            readTimeout = 15_000
            setRequestProperty("Accept", "application/vnd.github+json")
            // A generic client name; no device or user details.
            setRequestProperty("User-Agent", "Messages-Android-Updater")
        }
        try {
            if (conn.responseCode == 404) return null
            if (conn.responseCode !in 200..299) throw IllegalStateException("GitHub returned ${conn.responseCode}")
            val o = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            val assets = o.optJSONArray("assets")
            val apk = (0 until (assets?.length() ?: 0)).map { assets!!.getJSONObject(it) }
                .firstOrNull { it.optString("name").endsWith(".apk", ignoreCase = true) }
            return Release(
                version = o.optString("tag_name").removePrefix("v").removePrefix("V"),
                notes = o.optString("body").trim(),
                pageUrl = o.optString("html_url"),
                apkUrl = apk?.optString("browser_download_url")?.takeIf { it.isNotBlank() },
                apkSize = apk?.optLong("size") ?: 0L,
                publishedAt = o.optString("published_at").takeIf { it.isNotBlank() },
            )
        } finally {
            conn.disconnect()
        }
    }

    /** Downloads [r]'s APK to the app's cache, reporting 0..1, and returns the checked file. */
    fun download(r: Release, onProgress: (Double) -> Unit): File {
        val url = r.apkUrl ?: throw IllegalStateException("This release has no APK")
        val dir = File(context.cacheDir, "updates").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val part = File(dir, "messages-${r.version}.apk.part")
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 10_000
            readTimeout = 30_000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "Messages-Android-Updater")
        }
        try {
            if (conn.responseCode !in 200..299) throw IllegalStateException("Download failed (${conn.responseCode})")
            val total = conn.contentLengthLong.takeIf { it > 0 } ?: r.apkSize
            var done = 0L
            var last = 0L
            conn.inputStream.use { input ->
                part.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        done += n
                        if (total > 0 && done - last > 256 * 1024) {
                            last = done
                            onProgress(done.toDouble() / total)
                        }
                    }
                }
            }
        } finally {
            conn.disconnect()
        }
        val apk = File(dir, "messages-${r.version}.apk")
        part.renameTo(apk)
        verify(apk)
        onProgress(1.0)
        return apk
    }

    /** Refuses a file that isn't a newer version of this app signed with the same key. */
    private fun verify(apk: File) {
        val pm = context.packageManager
        val info = pm.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNING_CERTIFICATES)
            ?: fail(apk, "The download isn't a valid app")
        if (info.packageName != context.packageName) fail(apk, "The download is a different app")
        val installed = pm.getPackageInfo(context.packageName, 0)
        if (info.longVersionCode <= installed.longVersionCode) fail(apk, "The download isn't newer than this version")
        val signers = info.signingInfo?.apkContentsSigners.orEmpty()
        if (signers.isEmpty() || signers.any { !pm.hasSigningCertificate(context.packageName, it.toByteArray(), PackageManager.CERT_INPUT_RAW_X509) }) {
            fail(apk, "The download isn't signed by this app's developer")
        }
    }

    private fun fail(apk: File, why: String): Nothing {
        apk.delete()
        throw SecurityException(why)
    }

    /** Whether Android lets this app open the installer (Settings → Install unknown apps). */
    fun canInstall(): Boolean = context.packageManager.canRequestPackageInstalls()

    /** Opens Android's installer for a downloaded, checked APK. */
    fun installIntent(apk: File): Intent = Intent(Intent.ACTION_VIEW)
        .setDataAndType(
            FileProvider.getUriForFile(context, "${context.packageName}.exports", apk),
            "application/vnd.android.package-archive",
        )
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)

    /** The downloaded APK for [version], if it is still in the cache. */
    fun downloaded(version: String): File? =
        File(context.cacheDir, "updates/messages-$version.apk").takeIf { it.exists() }

    companion object {
        /** Where releases are published (public, so the phone needs no login). */
        const val REPO = "SonuSinghRajpoot/messages"
        private const val LATEST = "https://api.github.com/repos/$REPO/releases/latest"

        /** True when [latest] ("1.2.0", "v1.2") is a higher version than [current]. */
        fun isNewer(latest: String, current: String): Boolean {
            fun parts(v: String) = v.trim().removePrefix("v").substringBefore('-').substringBefore('+')
                .split('.').map { it.toIntOrNull() ?: 0 }
            val a = parts(latest)
            val b = parts(current)
            for (i in 0 until maxOf(a.size, b.size)) {
                val x = a.getOrElse(i) { 0 }
                val y = b.getOrElse(i) { 0 }
                if (x != y) return x > y
            }
            return false
        }
    }
}
