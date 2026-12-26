package br.ufu.gestor.mobile

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.security.NoSuchAlgorithmException
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/** Established password KDF on a background task queue, not Android's UI thread. */
class LocalPasswordDeriver(engine: FlutterEngine) {
    private val messenger = engine.dartExecutor.binaryMessenger
    private val channel = MethodChannel(messenger, "br.ufu.gestor.mobile/local-security",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "derivePassword") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val password = call.argument<String>("password")
            val salt = call.argument<ByteArray>("salt")
            if (password == null || salt?.size != 32) {
                result.error("INVALID_INPUT", "Dados de acesso inválidos.", null)
                return@setMethodCallHandler
            }
            val chars = password.toCharArray()
            val spec = PBEKeySpec(chars, salt, 600000, 256)
            try {
                val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec)
                result.success(key.encoded)
            } catch (_: NoSuchAlgorithmException) {
                result.error("UNSUPPORTED", "Verificação nativa indisponível.", null)
            } catch (_: Exception) {
                result.error("DERIVE_FAILED", "Não foi possível verificar o acesso.", null)
            } finally {
                spec.clearPassword()
                chars.fill('\u0000')
            }
        }
    }
    fun dispose() = channel.setMethodCallHandler(null)
}
