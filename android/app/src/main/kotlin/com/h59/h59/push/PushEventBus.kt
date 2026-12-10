package com.h59.h59.push

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicReference

/** Process-local fan-out of metadata-only events to the Dart EventChannel. */
object PushEventBus {
    private val sink = AtomicReference<EventChannel.EventSink?>(null)
    private val pending = ArrayDeque<Map<String, Any?>>()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(s: EventChannel.EventSink) = synchronized(this) {
        sink.set(s)
        flushLocked(s)
    }

    fun detach() = synchronized(this) { sink.set(null) }

    fun emit(event: Map<String, Any?>) {
        synchronized(this) {
            if (pending.size >= 128) pending.removeFirst() // bounded, metadata only
            pending.addLast(event)
            if (sink.get() == null) return
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            synchronized(this) {
                sink.get()?.let { flushLocked(it) }
            }
        } else {
            mainHandler.post {
                synchronized(this) {
                    sink.get()?.let { flushLocked(it) }
                }
            }
        }
    }

    private fun flushLocked(s: EventChannel.EventSink) {
        while (pending.isNotEmpty()) {
            val ev = pending.first()
            try {
                s.success(ev)
                pending.removeFirst()
            } catch (t: Throwable) {
                // Engine went away between read and call: keep in pending and drop stale sink.
                sink.compareAndSet(s, null)
                break
            }
        }
    }
}
