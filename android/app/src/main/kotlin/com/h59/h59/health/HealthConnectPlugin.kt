package com.h59.h59.health

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Length
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.lang.ref.WeakReference
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneOffset

/**
 * Opt-in, write-only Android Health Connect bridge.
 *
 * Channel: `com.h59.h59/health_connect` (the Dart contract lives in
 * `lib/health_connect.dart`; row shapes are produced by the pure mapping
 * function `buildHealthConnectRecords`).
 *
 * Safety invariants:
 *  - Nothing is written unless Health Connect reports SDK_AVAILABLE and all
 *    declared write permissions are granted.
 *  - A malformed row fails the whole call (`HC_BAD_RECORD`); rows are never
 *    silently dropped and reported as success.
 *  - SecurityException / unavailable / no-activity states return typed
 *    PlatformExceptions. No exception escapes the MethodChannel handler.
 *  - No notification text, SMS body, phone number or package name is read.
 */
class HealthConnectPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "com.h59.h59/health_connect"

        private const val TAG = "H59HealthConnect"

        /** Error codes mirrored by `HealthConnectFailure` in Dart. */
        private const val HC_UNAVAILABLE = "HC_UNAVAILABLE"
        private const val HC_UPDATE_NEEDED = "HC_UPDATE_NEEDED"
        private const val HC_PERMISSION_DENIED = "HC_PERMISSION_DENIED"
        private const val HC_NO_ACTIVITY = "HC_NO_ACTIVITY"
        private const val HC_NO_CONTEXT = "HC_NO_CONTEXT"
        private const val HC_BUSY = "HC_BUSY"
        private const val HC_BAD_ARGS = "HC_BAD_ARGS"
        private const val HC_BAD_RECORD = "HC_BAD_RECORD"
        private const val HC_WRITE_FAILED = "HC_WRITE_FAILED"

        private const val REQ_HEALTH_PERMISSIONS = 0x4851 // 'HQ'

        /** Only WRITE permissions are requested: this export never reads. */
        val WRITE_PERMISSIONS: Set<String> = setOf(
            HealthPermission.getWritePermission(StepsRecord::class),
            HealthPermission.getWritePermission(DistanceRecord::class),
            HealthPermission.getWritePermission(ExerciseSessionRecord::class),
            HealthPermission.getWritePermission(HeartRateRecord::class),
            HealthPermission.getWritePermission(SleepSessionRecord::class),
        )

        private val BAND_METADATA: Metadata =
            Metadata.autoRecorded(Device(type = Device.TYPE_WATCH))

        /** Stable clientRecordId prevents duplicate rows on repeated export. */
        private fun metadataFor(row: Map<*, *>): Metadata {
            val id = row["clientRecordId"] as? String
            return if (id.isNullOrEmpty()) {
                BAND_METADATA
            } else {
                Metadata.autoRecordedWithId(id, Device(type = Device.TYPE_WATCH))
            }
        }

        /** The band reports a daily total, not an in-day workout timeline. */
        private const val EXERCISE_NOTE =
            "H59 band daily active-minute total; the interval is the reporting day."

        private class BadRecord(code: String, message: String) : Exception(message) {
            val code: String = code
        }
    }

    private val job = SupervisorJob()
    private val scope = CoroutineScope(job + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var context: Context? = null
    private var methodChannel: MethodChannel? = null
    private var activityRef: WeakReference<Activity>? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    /**
     * Flutter's ActivityPluginBinding in this engine version exposes the legacy
     * activity-result listener API, not registerForActivityResult. We drive the
     * Health Connect contract manually so no lifecycle registration is needed.
     */
    private val permissionResultListener =
        PluginRegistry.ActivityResultListener { requestCode, resultCode, data ->
            if (requestCode != REQ_HEALTH_PERMISSIONS) {
                false
            } else {
                val result = pendingPermissionResult
                pendingPermissionResult = null
                if (result != null) {
                    val granted = try {
                        PermissionController.createRequestPermissionResultContract()
                            .parseResult(resultCode, data)
                    } catch (error: Throwable) {
                        android.util.Log.w(TAG, "Could not parse permission result", error)
                        emptySet<String>()
                    }
                    if (granted.containsAll(WRITE_PERMISSIONS)) {
                        result.success(true)
                    } else {
                        result.error(
                            HC_PERMISSION_DENIED,
                            "Health Connect write permission was not fully granted.",
                            null
                        )
                    }
                }
                true
            }
        }

    // ------------------------------------------------------------------
    // Flutter lifecycle
    // ------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        detachActivity()
        context = null
        job.cancel()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        detachActivity()
        activityBinding = binding
        activityRef = WeakReference(binding.activity)
        binding.addActivityResultListener(permissionResultListener)
    }

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        failPendingPermission(HC_NO_ACTIVITY, "Activity went away before a permission result.")
        activityBinding?.removeActivityResultListener(permissionResultListener)
        activityBinding = null
        activityRef = null
    }

    // ------------------------------------------------------------------
    // MethodChannel dispatch
    // ------------------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.error(HC_NO_CONTEXT, "Health Connect plugin is not attached.", null)
            return
        }
        try {
            when (call.method) {
                "isAvailable" -> result.success(sdkStatus(ctx) == HealthConnectClient.SDK_AVAILABLE)
                "hasPermissions" -> hasPermissions(ctx, result)
                "requestPermissions" -> requestPermissions(ctx, result)
                "writeVitals" -> writeVitals(ctx, call, result)
                else -> result.notImplemented()
            }
        } catch (error: BadRecord) {
            result.error(error.code, error.message, null)
        } catch (error: SecurityException) {
            result.error(HC_PERMISSION_DENIED, error.message ?: "Permission denied.", null)
        } catch (error: Throwable) {
            android.util.Log.e(TAG, "Health Connect channel error in ${call.method}", error)
            result.error(HC_WRITE_FAILED, error.message ?: error.toString(), null)
        }
    }

    private fun sdkStatus(ctx: Context): Int = try {
        HealthConnectClient.getSdkStatus(ctx)
    } catch (error: Throwable) {
        HealthConnectClient.SDK_UNAVAILABLE
    }

    /** Returns false (never "success") when unavailable; typed error otherwise. */
    private fun hasPermissions(ctx: Context, result: MethodChannel.Result) {
        scope.launch {
            try {
                requireAvailable(ctx)
                val client = HealthConnectClient.getOrCreate(ctx)
                val granted = client.permissionController.getGrantedPermissions()
                result.success(granted.containsAll(WRITE_PERMISSIONS))
            } catch (error: SecurityException) {
                result.error(HC_PERMISSION_DENIED, error.message ?: "Permission denied.", null)
            } catch (error: HealthUnavailable) {
                result.error(error.code, error.message, null)
            } catch (error: Throwable) {
                result.error(HC_WRITE_FAILED, error.message ?: error.toString(), null)
            }
        }
    }

    private fun requestPermissions(ctx: Context, result: MethodChannel.Result) {
        if (pendingPermissionResult != null) {
            result.error(HC_BUSY, "A Health Connect permission request is already open.", null)
            return
        }
        val activity = activityRef?.get()
        if (activity == null) {
            result.error(HC_NO_ACTIVITY, "No Activity is attached to request permissions.", null)
            return
        }
        try {
            requireAvailable(ctx)
        } catch (error: HealthUnavailable) {
            result.error(error.code, error.message, null)
            return
        }
        val intent = try {
            PermissionController.createRequestPermissionResultContract()
                .createIntent(activity, WRITE_PERMISSIONS)
        } catch (error: Throwable) {
            result.error(
                HC_NO_ACTIVITY,
                error.message ?: "Could not create the Health Connect permission intent.",
                null
            )
            return
        }
        pendingPermissionResult = result
        // startActivityForResult must be called on the main thread.
        mainHandler.post {
            val active = pendingPermissionResult
            if (active == null || activityRef?.get() == null) return@post
            try {
                activity.startActivityForResult(intent, REQ_HEALTH_PERMISSIONS)
            } catch (error: Throwable) {
                pendingPermissionResult = null
                active.error(
                    HC_NO_ACTIVITY,
                    error.message ?: "Could not open Health Connect permissions.",
                    null
                )
            }
        }
    }

    private fun writeVitals(ctx: Context, call: MethodCall, result: MethodChannel.Result) {
        val rows = parseRows(call.arguments)
        scope.launch {
            try {
                requireAvailable(ctx)
                val client = HealthConnectClient.getOrCreate(ctx)
                val granted = client.permissionController.getGrantedPermissions()
                if (!granted.containsAll(WRITE_PERMISSIONS)) {
                    result.error(
                        HC_PERMISSION_DENIED,
                        "Health Connect write permissions are not granted.",
                        null
                    )
                    return@launch
                }
                val response = client.insertRecords(rows)
                val written = response.recordIdsList.size
                if (written != rows.size) {
                    result.error(
                        HC_WRITE_FAILED,
                        "Health Connect acknowledged $written of ${rows.size} rows.",
                        null
                    )
                } else {
                    result.success(mapOf("written" to written, "requested" to rows.size))
                }
            } catch (error: SecurityException) {
                result.error(HC_PERMISSION_DENIED, error.message ?: "Permission denied.", null)
            } catch (error: HealthUnavailable) {
                result.error(error.code, error.message, null)
            } catch (error: Throwable) {
                android.util.Log.e(TAG, "Health Connect insert failed", error)
                result.error(HC_WRITE_FAILED, error.message ?: error.toString(), null)
            }
        }
    }

    private fun requireAvailable(ctx: Context) {
        when (sdkStatus(ctx)) {
            HealthConnectClient.SDK_AVAILABLE -> Unit
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED ->
                throw HealthUnavailable(
                    HC_UPDATE_NEEDED,
                    "Health Connect needs an update before data can be exported."
                )
            else -> throw HealthUnavailable(
                HC_UNAVAILABLE,
                "Health Connect is not available on this device."
            )
        }
    }

    private class HealthUnavailable(val code: String, message: String) : Exception(message)

    private fun failPendingPermission(code: String, message: String) {
        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        try {
            result.error(code, message, null)
        } catch (error: Throwable) {
            android.util.Log.w(TAG, "Could not fail pending permission result", error)
        }
    }

    // ------------------------------------------------------------------
    // Dart row -> Health Connect Record (fail closed on bad data)
    // ------------------------------------------------------------------

    private fun parseRows(arguments: Any?): List<Record> {
        val args = arguments as? Map<*, *>
            ?: throw BadRecord(HC_BAD_ARGS, "Expected a map of Health Connect rows.")
        val raw = args["records"] as? List<*>
            ?: throw BadRecord(HC_BAD_ARGS, "Expected a 'records' list.")
        if (raw.isEmpty()) return emptyList()
        return raw.map { row -> parseRow(row as? Map<*, *> ?: badRow()) }
    }

    private fun badRow(): Nothing = throw BadRecord(HC_BAD_RECORD, "Malformed Health Connect row.")

    private fun parseRow(row: Map<*, *>): Record {
        val type = row["type"] as? String ?: badRow()
        val startMs = longOf(row, "startMs")
        val endMs = longOf(row, "endMs")
        if (startMs <= 0L || endMs <= startMs) {
            throw BadRecord(HC_BAD_RECORD, "Row has an invalid time interval.")
        }
        val start = Instant.ofEpochMilli(startMs)
        val end = Instant.ofEpochMilli(endMs)
        val startOffset = ZoneOffset.ofTotalSeconds(intOf(row, "startOffsetSeconds"))
        val endOffset = ZoneOffset.ofTotalSeconds(intOf(row, "endOffsetSeconds"))

        return when (type) {
            "steps" -> {
                val count = longOf(row, "count")
                if (count < 1L || count > 1_000_000L) badRow()
                StepsRecord(
                    startTime = start,
                    startZoneOffset = startOffset,
                    endTime = end,
                    endZoneOffset = endOffset,
                    count = count,
                    metadata = metadataFor(row)
                )
            }
            "distance" -> {
                val meters = doubleOf(row, "distanceMeters")
                if (!meters.isFinite() || meters <= 0.0) badRow()
                DistanceRecord(
                    startTime = start,
                    startZoneOffset = startOffset,
                    endTime = end,
                    endZoneOffset = endOffset,
                    distance = Length.meters(meters),
                    metadata = metadataFor(row)
                )
            }
            "exercise" -> ExerciseSessionRecord(
                startTime = start,
                startZoneOffset = startOffset,
                endTime = end,
                endZoneOffset = endOffset,
                metadata = metadataFor(row),
                exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT,
                notes = EXERCISE_NOTE
            )
            "heartRate" -> {
                val bpm = longOf(row, "bpm")
                if (bpm < 1L || bpm > 300L) badRow()
                HeartRateRecord(
                    startTime = start,
                    startZoneOffset = startOffset,
                    endTime = end,
                    endZoneOffset = endOffset,
                    samples = listOf(HeartRateRecord.Sample(time = end, beatsPerMinute = bpm)),
                    metadata = metadataFor(row)
                )
            }
            "sleep" -> {
                val rawStages = row["stages"] as? List<*>
                    ?: throw BadRecord(HC_BAD_RECORD, "Sleep row has no stages.")
                if (rawStages.isEmpty()) badRow()
                val stages = rawStages.map { stage -> parseStage(stage as? Map<*, *> ?: badRow(), start, end) }
                SleepSessionRecord(
                    startTime = start,
                    startZoneOffset = startOffset,
                    endTime = end,
                    endZoneOffset = endOffset,
                    metadata = metadataFor(row),
                    stages = stages
                )
            }
            else -> throw BadRecord(HC_BAD_RECORD, "Unknown Health Connect row type: $type")
        }
    }

    private fun parseStage(
        stage: Map<*, *>,
        sessionStart: Instant,
        sessionEnd: Instant
    ): SleepSessionRecord.Stage {
        val startMs = longOf(stage, "startMs")
        val endMs = longOf(stage, "endMs")
        if (startMs < sessionStart.toEpochMilli() ||
            endMs > sessionEnd.toEpochMilli() ||
            endMs <= startMs
        ) {
            throw BadRecord(HC_BAD_RECORD, "Sleep stage is outside the session interval.")
        }
        val stageType = when (stage["stage"] as? String) {
            "deep" -> SleepSessionRecord.STAGE_TYPE_DEEP
            "light" -> SleepSessionRecord.STAGE_TYPE_LIGHT
            "rem" -> SleepSessionRecord.STAGE_TYPE_REM
            else -> throw BadRecord(HC_BAD_RECORD, "Unsupported sleep stage.")
        }
        return SleepSessionRecord.Stage(
            startTime = Instant.ofEpochMilli(startMs),
            endTime = Instant.ofEpochMilli(endMs),
            stage = stageType
        )
    }

    private fun longOf(map: Map<*, *>, key: String): Long =
        (map[key] as? Number)?.toLong()
            ?: throw BadRecord(HC_BAD_RECORD, "Missing or invalid '$key'.")

    private fun intOf(map: Map<*, *>, key: String): Int =
        (map[key] as? Number)?.toInt() ?: 0

    private fun doubleOf(map: Map<*, *>, key: String): Double =
        (map[key] as? Number)?.toDouble()
            ?: throw BadRecord(HC_BAD_RECORD, "Missing or invalid '$key'.")
}
