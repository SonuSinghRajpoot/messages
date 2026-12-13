package com.mysms.app.bridge

import android.app.role.RoleManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_WEAK
import android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal

fun Context.isDefaultSmsApp(): Boolean =
    getSystemService(RoleManager::class.java)?.isRoleHeld(RoleManager.ROLE_SMS) == true

private const val AUTHENTICATORS = BIOMETRIC_WEAK or DEVICE_CREDENTIAL

/** True when the phone has a fingerprint, face or screen lock that can unlock MySMS. */
fun Context.canUseAppLock(): Boolean =
    getSystemService(BiometricManager::class.java).canAuthenticate(AUTHENTICATORS) == BiometricManager.BIOMETRIC_SUCCESS

/** Shows the system fingerprint / face / screen-lock prompt. */
fun Context.authenticate(title: String, done: (Boolean) -> Unit) {
    val prompt = BiometricPrompt.Builder(this).setTitle(title).setAllowedAuthenticators(AUTHENTICATORS).build()
    var answered = false
    prompt.authenticate(CancellationSignal(), mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
            if (!answered) { answered = true; done(true) }
        }

        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
            if (!answered) { answered = true; done(false) }
        }
    })
}
