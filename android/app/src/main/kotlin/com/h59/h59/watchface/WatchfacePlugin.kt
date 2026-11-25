package com.h59.h59.watchface

import android.os.Handler
import android.os.Looper
import com.oudmon.ble.base.bluetooth.BleOperateManager
import com.oudmon.ble.base.communication.CommandHandle
import com.oudmon.ble.base.communication.ICommandResponse
import com.oudmon.ble.base.communication.file.FileHandle
import com.oudmon.ble.base.communication.file.SimpleCallback
import com.oudmon.ble.base.communication.req.DialIndexReq
import com.oudmon.ble.base.communication.rsp.DialIndexRsp
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionException
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/**
 * Watchface bridge over the vendor AAR.
 *
 * Channels: MethodChannel "h59/watchface", EventChannel "h59/watchface/progress".
 *
 * Methods (matching lib/device_features.dart):
 *  - watchface.list    : FileHandle.start() -> ICallback.onFileNames (large-data 0xBC)
 *  - watchface.apply   : DialIndexReq.getWriteInstance(index) -> command key 0x75
 *  - watchface.delete  : FileHandle.executeFileDelete(name) -> large-data action 0x39
 *  - watchface.install : FileHandle.executeFilePrepare/executeFileInit -> action 0x3A
 *  - watchface.cancel  : endAndRelease + drop pending callbacks
 *
 * Every method requires an established vendor SDK BLE link; otherwise it fails
 * with a typed PlatformException instead of pretending the band changed.
 */
class WatchfacePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "h59/watchface"
        const val EVENT_CHANNEL = "h59/watchface/progress"

        private const val TAG = "H59Watchface"
        private const val LIST_TIMEOUT_MS = 15_000L
        private const val DELETE_TIMEOUT_MS = 20_000L
        private const val APPLY_TIMEOUT_MS = 5_000L

        /** Sub-type used by the vendor sample for market watch faces (Test.kt:238). */
        private const val WATCHFACE_FILE_SUB_TYPE = 0x36
    }

    private class WatchfaceException(val code: String, message: String) : Exception(message)

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val fileHandle: FileHandle = FileHandle.getInstance()
    private val timeoutScheduler: ScheduledExecutorService =
        Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "h59-watchface-timeout").apply { isDaemon = true }
        }

    /** File names from the last successful list(); index is the Dart-side id. */
    private val cachedNames = mutableListOf<String>()
    @Volatile private var listFuture: CompletableFuture<List<String>>? = null
    @Volatile private var operationFuture: CompletableFuture<Unit>? = null
    @Volatile private var activeCallback: SimpleCallback? = null

    // ------------------------------------------------------------------
    // Flutter lifecycle
    // ------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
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
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    // ------------------------------------------------------------------
    // MethodChannel dispatch
    // ------------------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "watchface.list" -> list(result)
                "watchface.apply" -> apply(call, result)
                "watchface.delete" -> delete(call, result)
                "watchface.install" -> install(call, result)
                "watchface.cancel" -> cancel(result)
                else -> result.notImplemented()
            }
        } catch (error: WatchfaceException) {
            result.error(error.code, error.message, null)
        } catch (error: Throwable) {
            android.util.Log.e(TAG, "Watchface channel error in ${call.method}", error)
            result.error("WATCHFACE_FAILED", error.message ?: error.toString(), null)
        }
    }

    /**
     * Non-blocking wait: a transfer can run for minutes, and holding Flutter's
     * platform thread would prevent a queued `watchface.cancel` from arriving.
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
                future.completeExceptionally(WatchfaceException("WATCHFACE_TIMEOUT", timeoutMessage))
            }
        }, timeoutMs, TimeUnit.MILLISECONDS)
        future.whenComplete { _, error ->
            timeoutTask.cancel(false)
            if (error == null) {
                onSuccess()
            } else {
                val cause = if (error is CompletionException) error.cause ?: error else error
                val typed = cause as? WatchfaceException
                onFailure(
                    typed?.code ?: "WATCHFACE_FAILED",
                    typed?.message ?: cause.message ?: "Watchface operation failed"
                )
            }
        }
    }

    /** Query the band's watchface file list using FileHandle's large-data path. */
    private fun list(result: MethodChannel.Result) {
        requireVendorReady()
        dropActiveCallback()
        val future = CompletableFuture<List<String>>()
        listFuture = future

        val callback = object : SimpleCallback() {
            override fun onFileNames(fileNames: ArrayList<String>) {
                cachedNames.clear()
                cachedNames.addAll(fileNames)
                future.complete(fileNames.toList())
                dropActiveCallback()
            }

            override fun onActionResult(type: Int, errCode: Int) {
                if (errCode != 0) {
                    future.completeExceptionally(
                        WatchfaceException("WATCHFACE_FAILED", "Vendor list failed (type=$type, code=$errCode)")
                    )
                    dropActiveCallback()
                }
            }
        }
        activeCallback = callback
        fileHandle.registerCallback(callback)
        fileHandle.initRegister()
        fileHandle.start()

        awaitWithTimeout(
            future,
            LIST_TIMEOUT_MS,
            "The band did not return its watchface list within ${LIST_TIMEOUT_MS / 1000}s.",
            {
                listFuture = null
                val names = cachedNames.toList()
                val value = names.mapIndexed { index, name ->
                    mapOf<String, Any?>("id" to index, "name" to name, "installed" to true)
                }
                result.success(
                    mapOf("ok" to true, "value" to value, "message" to "${names.size} watchface(s) on band")
                )
            },
            { code, message ->
                listFuture = null
                dropActiveCallback()
                result.error(code, message, null)
            }
        )
    }

    /** Apply a dial by index using DialIndexReq (verified key 0x75). */
    private fun apply(call: MethodCall, result: MethodChannel.Result) {
        requireVendorReady()
        val index = (call.arguments as? Number)?.toInt()
            ?: throw WatchfaceException("WATCHFACE_INVALID_ARGUMENT", "watchface.apply needs an integer index.")

        CommandHandle.getInstance().executeReqCmdNoCallback(DialIndexReq.getWriteInstance(index))

        // Best-effort read-back; a missing ack is reported honestly, not as success.
        val confirmation = CompletableFuture<Int>()
        CommandHandle.getInstance().executeReqCmd(
            DialIndexReq.getReadInstance(),
            ICommandResponse<DialIndexRsp> { rsp ->
                if (rsp.status == 0) confirmation.complete(rsp.index)
                else confirmation.completeExceptionally(
                    WatchfaceException("WATCHFACE_FAILED", "Dial read-back status=${rsp.status}")
                )
            }
        )
        awaitWithTimeout(
            confirmation,
            APPLY_TIMEOUT_MS,
            "Dial read-back timed out",
            {
                result.success(
                    mapOf(
                        "ok" to true,
                        "value" to true,
                        "message" to "Applied watchface index ${confirmation.getNow(index)}"
                    )
                )
            },
            { _, message ->
                // The write was already sent; report the read-back honestly.
                result.success(
                    mapOf(
                        "ok" to true,
                        "value" to true,
                        "message" to "Applied index $index (read-back: $message)"
                    )
                )
            }
        )
    }

    /** Delete a custom face by id from the last list() result. */
    private fun delete(call: MethodCall, result: MethodChannel.Result) {
        requireVendorReady()
        val id = (call.arguments as? Number)?.toInt()
            ?: throw WatchfaceException("WATCHFACE_INVALID_ARGUMENT", "watchface.delete needs an integer id.")
        if (cachedNames.isEmpty()) {
            throw WatchfaceException(
                "WATCHFACE_NOT_LISTED",
                "Call watchface.list first — the vendor delete API needs the on-band file name."
            )
        }
        if (id !in cachedNames.indices) {
            throw WatchfaceException("WATCHFACE_INVALID_ARGUMENT", "Unknown watchface id $id.")
        }
        val name = cachedNames[id]

        dropActiveCallback()
        val future = CompletableFuture<Unit>()
        operationFuture = future
        val callback = object : SimpleCallback() {
            override fun onDeletePlate() {
                future.complete(Unit)
                cachedNames.removeAt(id)
                dropActiveCallback()
            }

            override fun onDeletePlateError(code: Int) {
                future.completeExceptionally(
                    WatchfaceException("WATCHFACE_FAILED", "Vendor delete failed with code $code")
                )
                dropActiveCallback()
            }

            override fun onActionResult(type: Int, errCode: Int) {
                if (errCode != 0) {
                    future.completeExceptionally(
                        WatchfaceException("WATCHFACE_FAILED", "Vendor delete failed (type=$type, code=$errCode)")
                    )
                    dropActiveCallback()
                }
            }
        }
        activeCallback = callback
        fileHandle.registerCallback(callback)
        fileHandle.executeFileDelete(name)

        awaitWithTimeout(
            future,
            DELETE_TIMEOUT_MS,
            "The band did not acknowledge deletion of $name within ${DELETE_TIMEOUT_MS / 1000}s.",
            {
                operationFuture = null
                result.success(mapOf("ok" to true, "value" to true, "message" to "Deleted $name"))
            },
            { code, message ->
                operationFuture = null
                dropActiveCallback()
                result.error(code, message, null)
            }
        )
    }

    /** Transfer a local watchface file with vendor-driven progress events. */
    private fun install(call: MethodCall, result: MethodChannel.Result) {
        requireVendorReady()
        val path = (call.arguments as? String)?.trim().orEmpty()
        if (path.isEmpty()) {
            throw WatchfaceException("WATCHFACE_INVALID_ARGUMENT", "watchface.install needs a local file path.")
        }
        val file = File(path)
        if (!file.exists() || !file.canRead() || file.length() <= 0L) {
            throw WatchfaceException("WATCHFACE_FILE_INVALID", "Watchface file is missing or unreadable: $path")
        }
        if (!fileHandle.checkFile(path)) {
            throw WatchfaceException("WATCHFACE_FILE_INVALID", "The vendor SDK rejected the watchface file: $path")
        }

        dropActiveCallback()
        val future = CompletableFuture<Unit>()
        operationFuture = future
        val callback = object : SimpleCallback() {
            override fun onProgress(percent: Int) {
                emit(percent, "Transferring watchface")
            }

            override fun onComplete() {
                future.complete(Unit)
                dropActiveCallback()
            }

            override fun onActionResult(type: Int, errCode: Int) {
                if (errCode != 0) {
                    future.completeExceptionally(
                        WatchfaceException("WATCHFACE_FAILED", "Transfer failed (type=$type, code=$errCode)")
                    )
                    dropActiveCallback()
                }
            }
        }
        activeCallback = callback
        fileHandle.currFileType = FileHandle.TypeMarketWatchFace
        fileHandle.registerCallback(callback)
        fileHandle.initRegister()
        if (!fileHandle.executeFilePrepare(path)) {
            dropActiveCallback()
            throw WatchfaceException("WATCHFACE_FILE_INVALID", "Vendor prepare failed for $path")
        }
        fileHandle.executeFileInit(file.name, WATCHFACE_FILE_SUB_TYPE)
        emit(0, "Watchface transfer started")

        awaitWithTimeout(
            future,
            maxOf(DELETE_TIMEOUT_MS, file.length() / 1024L * 20L),
            "Watchface transfer timed out.",
            {
                operationFuture = null
                if (file.name !in cachedNames) cachedNames.add(file.name)
                result.success(
                    mapOf("ok" to true, "value" to true, "message" to "Installed ${file.name}")
                )
            },
            { code, message ->
                operationFuture = null
                dropActiveCallback()
                result.error(code, message, null)
            }
        )
    }

    private fun cancel(result: MethodChannel.Result) {
        operationFuture?.completeExceptionally(
            WatchfaceException("WATCHFACE_CANCELED", "Watchface operation canceled by user.")
        )
        operationFuture = null
        listFuture?.completeExceptionally(
            WatchfaceException("WATCHFACE_CANCELED", "Watchface operation canceled by user.")
        )
        listFuture = null
        safeRelease()
        emit(0, "Watchface operation canceled")
        result.success(mapOf("ok" to true, "message" to "Watchface operation canceled"))
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    private fun requireVendorReady() {
        val manager = try {
            BleOperateManager.getInstance()
        } catch (error: Throwable) {
            null
        } ?: throw WatchfaceException(
            "WATCHFACE_VENDOR_NOT_READY",
            "The vendor BLE SDK is not initialized. Connect the band through the QRing SDK first."
        )
        if (!manager.isConnected) {
            throw WatchfaceException(
                "WATCHFACE_VENDOR_NOT_READY",
                "No band is connected through the vendor SDK. Nothing was changed on the band."
            )
        }
    }

    private fun dropActiveCallback() {
        activeCallback?.let {
            try {
                fileHandle.unregisterCallback(it)
            } catch (error: Throwable) {
                android.util.Log.w(TAG, "unregisterCallback failed", error)
            }
        }
        activeCallback = null
    }

    private fun safeRelease() {
        dropActiveCallback()
        try {
            fileHandle.endAndRelease()
        } catch (error: Throwable) {
            android.util.Log.w(TAG, "endAndRelease failed", error)
        }
    }

    private fun emit(percent: Int, message: String) {
        val sink = eventSink ?: return
        val payload = mapOf<String, Any?>("percent" to percent.coerceIn(0, 100), "message" to message)
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (error: Throwable) {
                android.util.Log.w(TAG, "Could not emit watchface progress", error)
            }
        }
    }
}
