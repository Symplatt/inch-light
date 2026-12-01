package com.example.inch_light

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobScheduler
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val dataExport by lazy { DataExport(this) }
    private val dataImport by lazy { DataImport(this) }
    private val noteImageExport by lazy { NoteImageExport(this) }
    private var workLogVolumeEnabled = false
    private var workLogVolumeChannel: MethodChannel? = null
    private val volumeHandler = Handler(Looper.getMainLooper())
    private var heldVolumeKey: Int? = null
    private val repeatVolumePage =
        object : Runnable {
            override fun run() {
                val key = heldVolumeKey ?: return
                if (!workLogVolumeEnabled) return
                changeWorkLogDay(key)
                volumeHandler.postDelayed(this, 500)
            }
        }

    private fun changeWorkLogDay(key: Int) {
        workLogVolumeChannel?.invokeMethod(
            "changeDay",
            if (key == KeyEvent.KEYCODE_VOLUME_DOWN) 1 else -1,
        )
    }

    private fun stopVolumePaging() {
        volumeHandler.removeCallbacks(repeatVolumePage)
        heldVolumeKey = null
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (
            workLogVolumeEnabled &&
                (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN ||
                    event.keyCode == KeyEvent.KEYCODE_VOLUME_UP)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                stopVolumePaging()
                heldVolumeKey = event.keyCode
                changeWorkLogDay(event.keyCode)
                volumeHandler.postDelayed(repeatVolumePage, 1000)
            } else if (event.action == KeyEvent.ACTION_UP && heldVolumeKey == event.keyCode) {
                stopVolumePaging()
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onPause() {
        stopVolumePaging()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) stopVolumePaging()
        super.onWindowFocusChanged(hasFocus)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        workLogVolumeChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inch_light/work_log_volume")
        workLogVolumeChannel?.setMethodCallHandler { call, result ->
            if (call.method == "setEnabled") {
                workLogVolumeEnabled = call.arguments == true
                if (!workLogVolumeEnabled) stopVolumePaging()
                result.success(null)
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inch_light/data_export")
            .setMethodCallHandler { call, result ->
                if (call.method == "syncBackup") {
                    val text = call.argument<String>("data")
                    if (text == null) {
                        result.error("data", "备份数据为空", null)
                        return@setMethodCallHandler
                    }
                    BackupRetention.executor.execute {
                        try {
                            BackupRetention.sync(applicationContext, text)
                            runOnUiThread { result.success(null) }
                        } catch (error: Exception) {
                            runOnUiThread { result.error("backup", "备份暂存失败", null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "importFile") {
                    dataImport.open(result)
                    return@setMethodCallHandler
                }
                if (call.method == "exportData") {
                    val text = call.argument<String>("data")
                    if (text == null) result.error("data", "导出数据为空", null)
                    else dataExport.export(text, result)
                } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inch_light/note_export")
            .setMethodCallHandler(noteImageExport)
    }

    @Deprecated("Android activity result compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            DataExport.REQUEST -> dataExport.onResult(resultCode, data)
            DataImport.REQUEST -> dataImport.onResult(resultCode, data)
            NoteImageExport.REQUEST -> noteImageExport.onResult(resultCode, data)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Overlay upgrades must stop the withdrawn backup test build's persisted job.
        (getSystemService(JOB_SCHEDULER_SERVICE) as JobScheduler).cancel(23001)
        getSharedPreferences("local_backup", MODE_PRIVATE).edit().clear().apply()
        // Upgrade cleanup only: cancel alarms created by the retired reminder plugin.
        val prefs = getSharedPreferences("retired_reminders", MODE_PRIVATE)
        if (!prefs.getBoolean("cleared_v2_0_2", false)) {
            val alarms = getSystemService(ALARM_SERVICE) as AlarmManager
            val intent =
                Intent()
                    .setClassName(
                        packageName,
                        "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver",
                    )
            for (id in 10000 until 10450) {
                val pending =
                    PendingIntent.getBroadcast(
                        this,
                        id,
                        intent,
                        PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
                    )
                if (pending != null) {
                    alarms.cancel(pending)
                    pending.cancel()
                }
            }
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
            prefs.edit().putBoolean("cleared_v2_0_2", true).apply()
        }
    }

    override fun onResume() {
        super.onResume()
        BackupRetention.schedule(applicationContext)
    }
}
