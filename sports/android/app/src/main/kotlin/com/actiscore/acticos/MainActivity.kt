package com.actiscore.acticos

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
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
