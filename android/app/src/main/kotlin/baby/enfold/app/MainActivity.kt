package baby.enfold.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var documents: CsvDocuments? = null
    private var storeChannel: MethodChannel? = null
    private var careChannel: MethodChannel? = null
    private var pendingAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        documents = CsvDocuments(this, flutterEngine.dartExecutor.binaryMessenger)
        storeChannel = registerStoreUpdates(flutterEngine.dartExecutor.binaryMessenger)
        val surfaces = CareSurfaces(applicationContext)
        careChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "baby.enfold.app/care").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeAction" -> {
                        result.success(pendingAction)
                        pendingAction = null
                    }
                    "availability" -> result.success(if (surfaces.allowed()) "allowed" else "blocked")
                    "publish" -> {
                        surfaces.publish(call.arguments as String)
                        result.success(null)
                    }
                    "settings" -> {
                        val target = when {
                            Build.VERSION.SDK_INT >= 26 && surfaces.channelBlocked() ->
                                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_CHANNEL_ID, CareSurfaces.CHANNEL)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            Build.VERSION.SDK_INT >= 26 ->
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(target)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (documents?.receive(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        documents?.dispose()
        documents = null
        storeChannel?.setMethodCallHandler(null)
        storeChannel = null
        careChannel?.setMethodCallHandler(null)
        careChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeShortcut(intent)
    }

    private fun takeShortcut(intent: Intent) {
        if (intent.action != CareSurfaces.ACTION) return
        pendingAction = intent.getStringExtra("command") ?: return
        intent.removeExtra("command")
        careChannel?.invokeMethod("actionReady", null)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (savedInstanceState == null) takeShortcut(intent)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "partner_activity",
                "Partner activity",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "When your co-parent logs a feed, diaper, or sleep"
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }
}
