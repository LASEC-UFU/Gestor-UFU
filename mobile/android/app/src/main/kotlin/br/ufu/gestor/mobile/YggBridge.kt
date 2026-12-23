package br.ufu.gestor.mobile

import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import yggtransport.EventListener
import yggtransport.EventStream
import yggtransport.Node
import yggtransport.Session
import yggtransport.Yggtransport

/** One userspace node for this app process; sessions never retarget a host. */
class YggBridge(messenger: BinaryMessenger) : YggTransportHostApi {
    private data class Bound(val destination: String, val session: Session)
    private data class Events(val machine: String, val stream: EventStream)
    companion object {
        private val lock = Any()
        private var flutter: YggTransportFlutterApi? = null
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        private var node: Node? = null
        private val sessions = ConcurrentHashMap<String, Bound>()
        private val events = ConcurrentHashMap<Long, Events>()
        private val nextId = AtomicLong()
    }
    init { flutter = YggTransportFlutterApi(messenger) }

    private suspend fun <T> io(block: () -> T): T = withContext(Dispatchers.IO) {
        try { block() }
        catch (_: Exception) {
            // Do not pass raw native errors (headers/URLs/credentials) to logs.
            throw FlutterError("private_transport", "Falha no transporte privado. Confira a rede, a disponibilidade do computador e o vínculo.", null)
        }
    }
    override suspend fun generateIdentity(): String = io { Yggtransport.generateIdentity() }
    override suspend fun start(identity: String, peers: String): String = io {
        synchronized(lock) {
            if (node == null) node = Yggtransport.newNode(identity, peers)
            node!!.address()
        }
    }
    private fun session(request: NativeRequest): Session {
        val destination = "${request.address}:${request.port}:${request.pin}"
        synchronized(lock) {
            val existing = sessions[request.machineId]
            if (existing != null) {
                check(existing.destination == destination) { "Destination identity changed" }
                return existing.session
            }
            val transport = checkNotNull(node)
            val session = transport.newSession(request.address, request.port, request.pin)
            sessions[request.machineId] = Bound(destination, session)
            return session
        }
    }
    override suspend fun request(request: NativeRequest): NativeReply = io {
        val response = session(request).request(request.method, request.path, request.headers, request.body, request.timeoutSeconds)
        NativeReply(status = response.status, headers = response.headers, body = response.body)
    }
    override suspend fun openEvents(request: NativeRequest): Long = io {
        val id = nextId.incrementAndGet()
        val stream = session(request).openEvents(request.headers, object : EventListener {
            override fun onMessage(message: String?) {
                scope.launch { try { flutter?.onEvent(id, message.orEmpty()) } catch (_: Exception) { } }
            }
            override fun onClosed(reason: String?) {
                events.remove(id)
                scope.launch { try { flutter?.onClosed(id, "Conexão encerrada") } catch (_: Exception) { } }
            }
        })
        events[id] = Events(request.machineId, stream)
        id
    }
    override suspend fun sendEvent(id: Long, message: String) { io { events[id]?.stream?.send(message); Unit } }
    override suspend fun closeEvents(id: Long) { io { events.remove(id)?.stream?.close(); Unit } }
    override suspend fun disconnectMachine(machineId: String) { io {
        events.entries.filter { it.value.machine == machineId }.forEach { events.remove(it.key)?.stream?.close() }
        sessions.remove(machineId)?.session?.close()
    } }
    override suspend fun stop() { io {
        events.values.forEach { it.stream.close() }; events.clear()
        sessions.values.forEach { it.session.close() }; sessions.clear()
        node?.stop(); node = null
    } }
}
