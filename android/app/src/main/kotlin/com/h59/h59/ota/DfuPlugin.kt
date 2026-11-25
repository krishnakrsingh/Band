package com.h59.h59.ota

import android.app.Application
import android.os.Handler
import android.os.Looper
import com.oudmon.ble.base.bluetooth.BleOperateManager
import com.oudmon.ble.base.communication.CommandHandle
import com.oudmon.ble.base.communication.Constants
import com.oudmon.ble.base.communication.DfuHandle
import com.oudmon.ble.base.communication.ICommandResponse
import com.oudmon.ble.base.communication.req.SimpleKeyReq
import com.oudmon.ble.base.communication.rsp.BatteryRsp
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionException
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native DFU bridge over the vendor AAR's [DfuHandle].
 *
 * Channels (names are part of the Dart contract in lib/device_features.dart):
 *  - MethodChannel "h59/dfu"
 *  - EventChannel  "h59/dfu/progress"
 *
 * Safety: nothing is flashed until an explicit `confirm: true` reaches
 * `dfu.initCallback`, the firmware file passes a 1024-byte-chunk CRC16
 * pre-flight, the band's battery is readable and >= 30 %, and `dfu.start` is
 * called. Every refusal is a typed PlatformException (never a silent no-op).
 *
 * The AAR itself performs the authoritative per-packet CRC16 validation during
 * the transfer (bytecode: DfuHandle.checkTheData -> CRC16.calcCrc16), and drives
 * the remaining steps through DfuHandle.IOpResult: type 1 -> init(),
 * type 2 -> sendPacket(), type 3 -> check(), type 4 -> endAndRelease().
 */
class DfuPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "h59/dfu"
        const val EVENT_CHANNEL = "h59/dfu/progress"

        /** FEATURE_PARITY §5.2 minimum for firmware updates. */
        const val MIN_BATTERY_PERCENT = 30

        /** Vendor firmware packets are assembled in 1024-byte chunks. */
        const val CHUNK_BYTES = 1024

        private const val TAG = "H59Dfu"
        private const val MAX_FIRMWARE_BYTES = 12L * 1024 * 1024 // DfuHandle.checkFile limit
        private const val BATTERY_TIMEOUT_MS = 8_000L
        private const val OTA_SWITCH_TIMEOUT_MS = 15_000L
        private const val TRANSFER_TIMEOUT_MS = 5L * 60 * 1000

        /** DfuHandle.switchToOta reports type 15 (javap: lambda$switchToOta$3). */
        private const val SWITCH_TO_OTA_TYPE = 15

        /** Ordinals must match the Dart enums in lib/device_features.dart. */
        private object Dart {
            const val IDLE = 0
            const val INITIALIZING = 1
            const val SWITCHING_TO_OTA = 2
            const val CHECKING_FILE = 3
            const val STARTING = 4
            const val TRANSFERRING = 5
            const val VERIFYING = 6
            const val FINISHING = 7
            const val SUCCESS = 8
            const val FAILED = 9
            const val CANCELED = 10

            const val INIT_CALLBACK = 0
            const val SWITCH_TO_OTA = 1
            const val CHECK_FILE = 2
            const val START = 3
            const val SEND_PACKET = 4
            const val CHECK = 5
            const val END_AND_RELEASE = 6
        }
    }

    private class DfuException(val code: String, message: String) : Exception(message)

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var application: Application? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private val dfu: DfuHandle = DfuHandle.getInstance()
    private val canceled = AtomicBoolean(false)
    private val timeoutScheduler: ScheduledExecutorService =
        Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "h59-dfu-timeout").apply { isDaemon = true }
        }

    @Volatile private var confirmed = false
    @Volatile private var firmwarePath = ""
    @Volatile private var firmwareCrc16 = 0
    @Volatile private var firmwareChunks = 0
    @Volatile private var switchFuture: CompletableFuture<Unit>? = null
    @Volatile private var transferFuture: CompletableFuture<Unit>? = null

    /** Kept after safeRelease so the later Dart steps can read the final result. */
    @Volatile private var completedTransfer: CompletableFuture<Unit>? = null

    // ------------------------------------------------------------------
    // Flutter lifecycle
    // ------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        application = binding.applicationContext as? Application
        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL).also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        safeRelease()
        timeoutScheduler.shutdownNow()
        eventChannel?.setStreamHandler(null)
        methodChannel?.setMethodCallHandler(null)
        eventChannel = null
        methodChannel = null
        eventSink = null
        application = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    // ------------------------------------------------------------------
    // MethodChannel dispatch — the 7 DfuHandle steps (+ cancel)
    // ------------------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "dfu.initCallback" -> initCallback(call, result)
                "dfu.switchToOta" -> switchToOta(result)
                "dfu.checkFile" -> checkFile(call, result)
                "dfu.start" -> start(call, result)
                "dfu.sendPacket" -> sendPacket(result)
                "dfu.check" -> check(result)
                "dfu.endAndRelease" -> endAndRelease(result)
                "dfu.cancel" -> cancel(result)
                else -> result.notImplemented()
            }
        } catch (error: DfuException) {
            result.error(error.code, error.message, null)
        } catch (error: Throwable) {
            android.util.Log.e(TAG, "DFU channel error in ${call.method}", error)
            result.error("OTA_FAILED", error.message ?: error.toString(), null)
        }
    }

    /** Step 1 — install callbacks, require explicit confirmation and a safe battery. */
    private fun initCallback(call: MethodCall, result: MethodChannel.Result) {
        canceled.set(false)
        confirmed = false
        firmwarePath = ""
        firmwareCrc16 = 0
        firmwareChunks = 0
        switchFuture = null
        transferFuture = null
        completedTransfer = null

        val args = call.arguments as? Map<*, *>
        val confirm = args?.get("confirm") as? Boolean ?: false
        val path = (args?.get("path") as? String)?.trim().orEmpty()
        val minimum = (args?.get("minBatteryPercent") as? Number)?.toInt()
            ?.coerceIn(1, 100) ?: MIN_BATTERY_PERCENT

        if (!confirm) {
            throw DfuException("OTA_NOT_CONFIRMED", "OTA refused: no explicit confirmation was supplied.")
        }
        if (path.isEmpty()) {
            throw DfuException("OTA_FILE_INVALID", "OTA refused: no firmware path was supplied.")
        }

        // Fail closed: if the vendor BLE link is not established, no flashing happens.
        requireVendorReady()
        val battery = readBandBattery()
            ?: throw DfuException(
                "OTA_BATTERY_UNKNOWN",
                "OTA refused: the band battery could not be read. Connect the band through the vendor SDK first."
            )
        if (battery < minimum) {
            throw DfuException(
                "OTA_LOW_BATTERY",
                "OTA refused: battery is $battery % — at least $minimum % is required."
            )
        }

        dfu.initCallback()
        confirmed = true
        firmwarePath = path
        emit(Dart.INITIALIZING, Dart.INIT_CALLBACK, 0, "DFU callbacks ready; battery $battery %")
        result.success(
            mapOf(
                "ok" to true,
                "batteryPercent" to battery,
                "message" to "DFU initialized; battery $battery %"
            )
        )
    }

    /**
     * Non-blocking wait: never hold Flutter's platform thread, otherwise a
     * queued `dfu.cancel` call could never arrive during a long transfer.
     */
    private fun awaitWithTimeout(
        future: CompletableFuture<*>,
        timeoutMs: Long,
        timeoutMessage: String,
        onSuccess: () -> Unit,
        onFailure: (String, String) -> Unit,
    ) {
        val timeoutTask = timeoutScheduler.schedule({
            if (!future.isDone) {
                future.completeExceptionally(DfuException("OTA_TIMEOUT", timeoutMessage))
            }
        }, timeoutMs, TimeUnit.MILLISECONDS)
        future.whenComplete { _, error ->
            timeoutTask.cancel(false)
            if (error == null) {
                onSuccess()
            } else {
                val cause = if (error is CompletionException) error.cause ?: error else error
                val typed = cause as? DfuException
                onFailure(
                    typed?.code ?: "OTA_FAILED",
                    typed?.message ?: cause.message ?: "DFU operation failed"
                )
            }
        }
    }

    /** Step 2 — TO_OTA (0x0F). DfuHandle.switchToOta reports type 15 on success. */
    private fun switchToOta(result: MethodChannel.Result) {
        if (!confirmed) throw notPrepared()
        val future = CompletableFuture<Unit>()
        switchFuture = future
        dfu.switchToOta(dfuCallback)
        awaitWithTimeout(
            future,
            OTA_SWITCH_TIMEOUT_MS,
            "The band did not acknowledge the switch-to-OTA command within ${OTA_SWITCH_TIMEOUT_MS / 1000}s.",
            {
                switchFuture = null
                emit(Dart.SWITCHING_TO_OTA, Dart.SWITCH_TO_OTA, 0, "Band switched to OTA mode")
                result.success(mapOf("ok" to true, "message" to "Band switched to OTA mode"))
            },
            { code, message ->
                switchFuture = null
                result.error(code, message, null)
            }
        )
    }

    /** Step 3 — file pre-flight: 1024-byte chunks, CRC16, then the vendor check. */
    private fun checkFile(call: MethodCall, result: MethodChannel.Result) {
        if (!confirmed) throw notPrepared()
        val path = ((call.arguments as? String)?.trim() ?: firmwarePath)
        if (path != firmwarePath) {
            throw DfuException("OTA_FILE_INVALID", "Firmware path changed after confirmation; restart OTA.")
        }
        val file = File(path)
        if (!file.exists() || !file.canRead() || file.length() <= 0L || file.length() > MAX_FIRMWARE_BYTES) {
            throw DfuException(
                "OTA_FILE_INVALID",
                "Firmware file is missing, unreadable, empty or larger than ${MAX_FIRMWARE_BYTES / 1024 / 1024} MB."
            )
        }

        val (crc, chunks) = crc16AndChunks(file)
        firmwareCrc16 = crc
        firmwareChunks = chunks
        emit(Dart.CHECKING_FILE, Dart.CHECK_FILE, 0, "Firmware: ${file.length()} bytes, $chunks chunks, CRC16=0x${"%04X".format(crc)}")

        if (!dfu.checkFile(path)) {
            throw DfuException("OTA_FILE_INVALID", "The vendor SDK rejected the firmware file: $path")
        }
        result.success(
            mapOf(
                "ok" to true,
                "crc16" to crc,
                "chunks" to chunks,
                "bytes" to file.length(),
                "message" to "Firmware verified: $chunks x $CHUNK_BYTES-byte chunks, CRC16=0x${"%04X".format(crc)}"
            )
        )
    }

    /** Step 4 — hand the transfer to DfuHandle.start; its callbacks drive 5-7. */
    private fun start(call: MethodCall, result: MethodChannel.Result) {
        if (!confirmed) throw notPrepared()
        val args = call.arguments as? Map<*, *>
        if (args?.get("confirm") != true) {
            throw DfuException("OTA_NOT_CONFIRMED", "OTA start refused: no explicit confirmation was supplied.")
        }
        val force = args["force"] as? Boolean ?: false
        if (firmwareCrc16 == 0 && firmwareChunks == 0) {
            throw DfuException("OTA_FILE_INVALID", "call dfu.checkFile before dfu.start.")
        }

        val future = CompletableFuture<Unit>()
        completedTransfer = null
        transferFuture = future
        emit(Dart.STARTING, Dart.START, 0, "Starting DFU transfer (force=$force)")
        dfu.start(dfuCallback, force)
        result.success(mapOf("ok" to true, "message" to "DFU transfer started"))
    }

    /** Step 5 — observe the callback-driven packet transfer without blocking. */
    private fun sendPacket(result: MethodChannel.Result) {
        val future = transferFuture ?: completedTransfer
            ?: throw DfuException("OTA_FAILED", "No DFU transfer is active; call dfu.start first.")
        val timeout = maxOf(TRANSFER_TIMEOUT_MS, firmwareChunks * 1000L)
        awaitWithTimeout(
            future,
            timeout,
            "Firmware transfer timed out after ${timeout / 1000}s.",
            {
                result.success(mapOf("ok" to true, "message" to "Firmware packets transferred"))
            },
            { code, message -> result.error(code, message, null) }
        )
    }

    /** Step 6 — verification runs inside DfuHandle; report its outcome. */
    private fun check(result: MethodChannel.Result) {
        val future = transferFuture ?: completedTransfer
            ?: throw DfuException("OTA_FAILED", "No DFU transfer is active; call dfu.start first.")
        if (!future.isDone) {
            throw DfuException("OTA_FAILED", "Firmware verification is not complete yet.")
        }
        emit(Dart.VERIFYING, Dart.CHECK, 100, "Firmware verification complete")
        result.success(mapOf("ok" to true, "message" to "Firmware verified on device"))
    }

    /** Step 7 — release the vendor callbacks and BLE overrides. */
    private fun endAndRelease(result: MethodChannel.Result) {
        emit(Dart.FINISHING, Dart.END_AND_RELEASE, 100, "Releasing DFU resources")
        safeRelease()
        result.success(mapOf("ok" to true, "message" to "DFU resources released"))
    }

    /** Explicit cancellation: abort and release, never leave the SDK mid-transfer. */
    private fun cancel(result: MethodChannel.Result) {
        canceled.set(true)
        transferFuture?.completeExceptionally(DfuException("OTA_CANCELED", "OTA canceled by user."))
        transferFuture = null
        switchFuture?.completeExceptionally(DfuException("OTA_CANCELED", "OTA canceled by user."))
        switchFuture = null
        completedTransfer = null
        safeRelease()
        emit(Dart.CANCELED, Dart.END_AND_RELEASE, 0, "OTA canceled by user")
        result.success(mapOf("ok" to true, "message" to "OTA canceled"))
    }

    // ------------------------------------------------------------------
    // Vendor callbacks
    // ------------------------------------------------------------------

    private val dfuCallback = object : DfuHandle.IOpResult {
        override fun onProgress(percent: Int) {
            emit(Dart.TRANSFERRING, Dart.SEND_PACKET, percent.coerceIn(0, 100), "Transferring firmware")
        }

        override fun onActionResult(type: Int, errCode: Int) {
            if (canceled.get()) return
            if (errCode != DfuHandle.RSP_OK) {
                val message = describeError(errCode)
                emit(Dart.FAILED, stepFor(type), -1, "$message (type=$type, code=$errCode)")
                val error = DfuException("OTA_FAILED", "$message (type=$type, code=$errCode)")
                completedTransfer = transferFuture
                transferFuture?.completeExceptionally(error)
                switchFuture?.completeExceptionally(error)
                safeRelease()
                return
            }
            when (type) {
                SWITCH_TO_OTA_TYPE -> {
                    emit(Dart.SWITCHING_TO_OTA, Dart.SWITCH_TO_OTA, 0, "Band switched to OTA mode")
                    switchFuture?.complete(Unit)
                }
                1 -> {
                    emit(Dart.INITIALIZING, Dart.START, 0, "DFU init acknowledged")
                    dfu.init()
                }
                2 -> {
                    emit(Dart.TRANSFERRING, Dart.SEND_PACKET, 50, "Sending firmware packets")
                    dfu.sendPacket()
                }
                3 -> {
                    emit(Dart.VERIFYING, Dart.CHECK, 100, "Verifying firmware on device")
                    dfu.check()
                }
                4 -> {
                    emit(Dart.SUCCESS, Dart.END_AND_RELEASE, 100, "Firmware update complete")
                    completedTransfer = transferFuture
                    transferFuture?.complete(Unit)
                    safeRelease()
                }
                else -> android.util.Log.i(TAG, "DFU action type=$type code=$errCode")
            }
        }
    }

    private fun stepFor(type: Int): Int = when (type) {
        SWITCH_TO_OTA_TYPE -> Dart.SWITCH_TO_OTA
        1 -> Dart.START
        2 -> Dart.SEND_PACKET
        3 -> Dart.CHECK
        4 -> Dart.END_AND_RELEASE
        else -> Dart.SEND_PACKET
    }

    private fun describeError(code: Int): String = when (code) {
        DfuHandle.RSP_OK -> "OK"
        DfuHandle.RSP_DATA_SIZE -> "firmware size mismatch"
        DfuHandle.RSP_DATA_CONTENT -> "firmware content mismatch"
        DfuHandle.RSP_CMD_STATUS -> "device rejected command"
        DfuHandle.RSP_CMD_FORMAT -> "command format error"
        DfuHandle.RSP_INNER -> "vendor SDK internal error"
        DfuHandle.RSP_LOW_BATTERY -> "device reports low battery"
        else -> "unknown DFU error $code"
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    private fun requireVendorReady() {
        val manager = try {
            BleOperateManager.getInstance()
        } catch (error: Throwable) {
            null
        } ?: throw DfuException(
            "OTA_VENDOR_NOT_READY",
            "The vendor BLE SDK is not initialized. Connect the band through the QRing SDK before OTA."
        )
        if (!manager.isConnected) {
            throw DfuException(
                "OTA_VENDOR_NOT_READY",
                "No band is connected through the vendor SDK. OTA was not started."
            )
        }
    }

    private fun readBandBattery(): Int? {
        return try {
            val future = CompletableFuture<Int>()
            CommandHandle.getInstance().executeReqCmd(
                SimpleKeyReq(Constants.CMD_GET_DEVICE_ELECTRICITY_VALUE),
                ICommandResponse<BatteryRsp> { rsp ->
                    if (rsp.status == 0) {
                        future.complete(rsp.batteryValue)
                    } else {
                        future.completeExceptionally(IllegalStateException("battery rsp status=${rsp.status}"))
                    }
                }
            )
            future.get(BATTERY_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        } catch (error: Throwable) {
            android.util.Log.w(TAG, "Battery read failed", error)
            null
        }
    }

    /** Modbus CRC16 (init 0xFFFF, poly 0xA001), streamed in 1024-byte chunks. */
    private fun crc16AndChunks(file: File): Pair<Int, Int> {
        var crc = 0xFFFF
        var chunks = 0
        val buffer = ByteArray(CHUNK_BYTES)
        FileInputStream(file).use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                chunks++
                for (i in 0 until read) {
                    var value = crc xor (buffer[i].toInt() and 0xFF)
                    repeat(8) {
                        value = if ((value and 1) != 0) (value ushr 1) xor 0xA001 else value ushr 1
                    }
                    crc = value and 0xFFFF
                }
            }
        }
        return crc to chunks
    }

    private fun notPrepared() = DfuException(
        "OTA_NOT_PREPARED",
        "Call dfu.initCallback with confirmation before any other DFU step."
    )

    private fun safeRelease() {
        try {
            dfu.endAndRelease()
        } catch (error: Throwable) {
            android.util.Log.w(TAG, "endAndRelease failed", error)
        }
        confirmed = false
        firmwarePath = ""
        firmwareCrc16 = 0
        firmwareChunks = 0
        switchFuture = null
        transferFuture = null
    }

    private fun emit(state: Int, step: Int, percent: Int, message: String) {
        val sink = eventSink ?: return
        val payload = mapOf<String, Any?>(
            "state" to state,
            "step" to step,
            "percent" to percent,
            "message" to message
        )
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (error: Throwable) {
                android.util.Log.w(TAG, "Could not emit DFU progress", error)
            }
        }
    }
}
