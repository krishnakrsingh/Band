package com.h59.h59.push

import io.flutter.plugin.common.EventChannel
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicReference

/** Process-local fan-out of metadata-only events to the Dart EventChannel. */
object PushEventBus {
    private val sink = AtomicReference<EventChannel.EventSink?>(null)
    private val pending = ArrayDeque<Map<String, Any?>>()

    fun attach(s: EventChannel.EventSink) = synchronized(this) {
        sink.set(s)
        while (pending.isNotEmpty()) {
            try {
                s.success(pending.removeFirst())
            } catch (t: Throwable) {
                sink.compareAndSet(s, null)
                break
            }
        }
    }

    fun detach() = synchronized(this) { sink.set(null) }

    fun emit(event: Map<String, Any?>) = synchronized(this) {
        val s = sink.get()
        if (s == null) {
            if (pending.size >= 128) pending.removeFirst() // bounded, metadata only
            pending.addLast(event)
        } else {
            try {
                s.success(event)
            } catch (t: Throwable) {
                // Engine went away between read and call: buffer instead of crashing.
                sink.compareAndSet(s, null)
                if (pending.size >= 128) pending.removeFirst()
                pending.addLast(event)
            }
        }
    }
}
