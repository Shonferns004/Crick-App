package com.actiscore.acticos

import android.Manifest
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.SoundPool
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    /** The answer the app waits for while the permission question is open. */
    private var waiting: MethodChannel.Result? = null

    /** The ring of the coin at the toss. */
    private var sounds: SoundPool? = null
    private var coin = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // The intro goes on from the launch picture. Without this Android
            // fades it out first, and the sign would go dark for a moment.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "actiscore/contacts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "numbers" -> numbers(result)
                    "settings" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                            ),
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "actiscore/screen")
            .setMethodCallHandler { call, result ->
                if (call.method != "awake") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (call.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "actiscore/battery")
            .setMethodCallHandler { call, result ->
                if (call.method == "left") result.success(batteryLeft()) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "actiscore/sound")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> loadSounds()
                    "play" -> {
                        loadSounds()
                        sounds?.play(coin, 0.8f, 0.8f, 1, 0, 1f)
                    }
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(null)
            }
    }

    /** Percent of the battery, or -1 while it charges or when nobody knows. */
    private fun batteryLeft(): Int {
        // The last news of the battery; nobody has to listen for it.
        val news = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return -1
        if (news.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0) return -1
        val level = news.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val full = news.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        return if (level < 0 || full <= 0) -1 else level * 100 / full
    }

    private fun loadSounds() {
        if (sounds != null) return
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_GAME)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val pool = SoundPool.Builder().setMaxStreams(2).setAudioAttributes(attributes).build()
        coin = pool.load(this, R.raw.coin, 1)
        sounds = pool
    }

    override fun onDestroy() {
        sounds?.release()
        sounds = null
        super.onDestroy()
    }

    private fun numbers(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
            read(result)
            return
        }
        waiting?.error("denied", null, null)
        waiting = result
        requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), CONTACTS_REQUEST)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != CONTACTS_REQUEST) return
        val result = waiting ?: return
        waiting = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            read(result)
        } else {
            // "blocked": Android will not ask again, only its settings can change it.
            val mayAskAgain = shouldShowRequestPermissionRationale(Manifest.permission.READ_CONTACTS)
            result.error(if (mayAskAgain) "denied" else "blocked", null, null)
        }
    }

    /** Only the numbers: no names, no e-mail addresses. */
    private fun read(result: MethodChannel.Result) {
        thread {
            val found = try {
                val list = LinkedHashSet<String>()
                contentResolver.query(Phone.CONTENT_URI, arrayOf(Phone.NUMBER), null, null, null)?.use { rows ->
                    while (rows.moveToNext()) rows.getString(0)?.let(list::add)
                }
                list.toList()
            } catch (_: Exception) {
                null
            }
            runOnUiThread {
                if (found == null) result.error("failed", null, null) else result.success(found)
            }
        }
    }

    private companion object {
        const val CONTACTS_REQUEST = 4711
    }
}
