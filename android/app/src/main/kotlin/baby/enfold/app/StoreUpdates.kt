package baby.enfold.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import com.google.android.play.core.review.ReviewInfo
import com.google.android.play.core.review.ReviewManagerFactory
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal fun Activity.registerStoreUpdates(messenger: BinaryMessenger): MethodChannel {
    val reviews by lazy { ReviewManagerFactory.create(applicationContext) }
    var pendingReview: ReviewInfo? = null
    return MethodChannel(messenger, "baby.enfold.app/store_updates").apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                // Dart checks the current screen again after the asynchronous
                // Play request. A late response must never interrupt a new task.
                "prepareReview" -> {
                    pendingReview = null
                    reviews.requestReviewFlow().addOnCompleteListener { task ->
                        if (task.isSuccessful) pendingReview = task.result
                        result.success(task.isSuccessful)
                    }
                }
                "requestReview" -> {
                    val info = pendingReview
                    pendingReview = null
                    if (info != null && !isFinishing && !isDestroyed && hasWindowFocus()) {
                        reviews.launchReviewFlow(this@registerStoreUpdates, info)
                            .addOnCompleteListener { result.success(null) }
                    } else {
                        result.success(null)
                    }
                }
                "checkPlay" -> {
                    // Only Play knows whether this device is in the rollout.
                    AppUpdateManagerFactory.create(applicationContext).appUpdateInfo
                        .addOnSuccessListener { info ->
                            result.success(
                                when (info.updateAvailability()) {
                                    UpdateAvailability.UPDATE_AVAILABLE -> info.availableVersionCode()
                                    UpdateAvailability.UPDATE_NOT_AVAILABLE -> 0
                                    else -> null
                                }
                            )
                        }
                        .addOnFailureListener { result.success(null) }
                }
                "openPlay" -> {
                    val listing = Uri.parse("https://play.google.com/store/apps/details?id=$packageName")
                    val intent = Intent(Intent.ACTION_VIEW, listing).setPackage("com.android.vending")
                    result.success(runCatching { startActivity(intent) }.isSuccess)
                }
                else -> result.notImplemented()
            }
        }
    }
}
