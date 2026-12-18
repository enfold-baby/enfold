package baby.enfold.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** No broad storage permission or persistent URI grant is needed. */
class CsvDocuments(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "baby.enfold.app/csv")
    private var reply: MethodChannel.Result? = null
    private var output: ByteArray? = null
    private var limit = 0

    init {
        channel.setMethodCallHandler { call, result ->
            if (reply != null) return@setMethodCallHandler result.error("busy", null, null)
            val intent = when (call.method) {
                "save" -> {
                    output = call.argument<ByteArray>("bytes")
                    Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        type = "text/csv"
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    }
                }
                "open" -> {
                    limit = call.arguments as Int
                    // Document providers sometimes report CSV as plain text or Excel.
                    Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                            "text/csv", "text/plain", "text/comma-separated-values",
                            "application/csv", "application/vnd.ms-excel", "application/octet-stream"
                        ))
                    }
                }
                else -> return@setMethodCallHandler result.notImplemented()
            }
            reply = result
            try {
                activity.startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), REQUEST)
            } catch (_: Exception) {
                finish(error = "picker")
            }
        }
    }

    fun receive(request: Int, status: Int, data: Intent?): Boolean {
        if (request != REQUEST || reply == null) return false
        val uri = data?.data
        if (status != Activity.RESULT_OK || uri == null) {
            finish()
        } else if (uri.scheme != "content") {
            finish(error = "document")
        } else {
            val bytes = output
            Thread {
                try {
                    val value = if (bytes == null) {
                        read(uri)
                    } else {
                        checkNotNull(activity.contentResolver.openOutputStream(uri, "wt")).use {
                            it.write(bytes)
                        }
                        true
                    }
                    activity.runOnUiThread { finish(value) }
                } catch (_: TooLarge) {
                    activity.runOnUiThread { finish(error = "too_large") }
                } catch (_: Exception) {
                    activity.runOnUiThread { finish(error = "document") }
                }
            }.start()
        }
        return true
    }

    private fun read(uri: Uri): ByteArray {
        val buffer = ByteArray(16384)
        val file = ByteArrayOutputStream()
        checkNotNull(activity.contentResolver.openInputStream(uri)).use { input ->
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (file.size() + n > limit) throw TooLarge()
                file.write(buffer, 0, n)
            }
        }
        return file.toByteArray()
    }

    private fun finish(value: Any? = null, error: String? = null) {
        val result = reply
        reply = null
        output = null
        if (error == null) result?.success(value) else result?.error(error, null, null)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        finish()
    }

    private class TooLarge : Exception()

    companion object {
        private const val REQUEST = 24031
    }
}
