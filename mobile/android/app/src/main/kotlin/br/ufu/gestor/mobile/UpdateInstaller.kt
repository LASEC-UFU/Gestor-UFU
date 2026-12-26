package br.ufu.gestor.mobile

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Opens Android's installer; installation always requires system confirmation. */
class UpdateInstaller(private val activity: Activity, engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "br.ufu.gestor.mobile/updates")
    private fun allowed() = Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "canInstall") {
                result.success(allowed())
                return@setMethodCallHandler
            }
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val folder = File(activity.cacheDir, "updates").canonicalFile
                val apk = call.argument<String>("path")?.let { File(it).canonicalFile }
                if (apk == null || apk.parentFile != folder || !apk.isFile || !apk.name.endsWith(".apk")) {
                    result.error("INVALID_APK", "Arquivo de atualização inválido.", null)
                    return@setMethodCallHandler
                }
                val pm = activity.packageManager
                @Suppress("DEPRECATION")
                val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                @Suppress("DEPRECATION")
                val incoming = pm.getPackageArchiveInfo(apk.path, flags)
                @Suppress("DEPRECATION")
                val installed = pm.getPackageInfo(activity.packageName, flags)
                if (incoming == null || incoming.packageName != activity.packageName) {
                    result.error("INVALID_PACKAGE", "O APK não pertence a este aplicativo.", null)
                    return@setMethodCallHandler
                }
                if (code(incoming) <= code(installed)) {
                    result.error("OLD_VERSION", "O APK não tem uma versão de instalação mais recente.", null)
                    return@setMethodCallHandler
                }
                val currentSigners = signers(installed, false)
                val acceptedSigners = signers(incoming, true)
                if (currentSigners.isEmpty() || !currentSigners.all { old -> acceptedSigners.any { it == old } }) {
                    result.error("SIGNATURE_MISMATCH", "Este APK foi assinado com outra chave. A atualização precisa usar a mesma assinatura da instalação atual. Seus dados foram preservados.", null)
                    return@setMethodCallHandler
                }
                if (!allowed()) {
                    activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")))
                    result.success("permission")
                    return@setMethodCallHandler
                }
                val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
                activity.startActivity(Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                result.success("started")
            } catch (_: Exception) {
                result.error("INSTALL_FAILED", "Não foi possível abrir o instalador do Android.", null)
            }
        }
    }
    @Suppress("DEPRECATION")
    private fun code(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo, history: Boolean): Array<Signature> =
        if (Build.VERSION.SDK_INT >= 28) {
            val signing = info.signingInfo
            if (history && signing?.hasMultipleSigners() == false) signing.signingCertificateHistory ?: emptyArray()
            else signing?.apkContentsSigners ?: emptyArray()
        } else info.signatures ?: emptyArray()

    fun dispose() = channel.setMethodCallHandler(null)
}
