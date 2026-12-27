package dev.retrodecktv.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import org.json.JSONObject

@Suppress("DEPRECATION")
object Updates {
    private val worker=Executors.newSingleThreadExecutor()
    private const val repo="PabuUwU/RetroDeckTV"
    private const val asset="RetroDeckTV.apk"
    private fun code(info:PackageInfo)=if(Build.VERSION.SDK_INT>=28) info.longVersionCode else info.versionCode.toLong()
    private fun signer(info:PackageInfo)=if(Build.VERSION.SDK_INT>=28) info.signingInfo?.apkContentsSigners?.singleOrNull() else info.signatures?.singleOrNull()

    fun run(activity:Activity,operation:String,reply:MethodChannel.Result) {
        worker.execute {
            try {
                val pm=activity.packageManager
                val flags=if(Build.VERSION.SDK_INT>=28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                val installed=pm.getPackageInfo(activity.packageName,flags)
                val version=installed.versionName ?: error("Versión inválida")
                val downloaded=File(activity.cacheDir,"updates/$asset")
                var intent:Intent?=null
                var target=version
                if(operation!="version"){
                    val json=fetch("https://api.github.com/repos/$repo/releases/latest") { input ->
                        val out=ByteArrayOutputStream()
                        input.copyLimited(out,1048576)
                        JSONObject(out.toString("UTF-8"))
                    }
                    val tag=json.getString("tag_name")
                    require(Regex("v[0-9]+[.][0-9]+[.][0-9]+").matches(tag))
                    target=tag.drop(1)
                    if(operation!="check"){
                        check(operation==target && target!=version) {"Vuelve a buscar actualizaciones"}
                        val list=json.getJSONArray("assets")
                        val item=(0 until list.length()).map {list.getJSONObject(it)}.single {it.getString("name")==asset}
                        val expected=item.getString("digest")
                        val size=item.getLong("size")
                        require(size in 1..(150L shl 20))
                        downloaded.parentFile!!.mkdirs()
                        val temp=File(downloaded.parentFile,"incoming.apk")
                        try {
                            fetch("https://github.com/$repo/releases/download/$tag/$asset",true){input->
                                temp.outputStream().use {check(input.copyLimited(it,size)==size)}
                            }
                            check("sha256:"+temp.sha256().joinToString(""){"%02x".format(it)}==expected)
                            val apk=pm.getPackageArchiveInfo(temp.path,flags) ?: error("APK no válido")
                            check(apk.packageName==activity.packageName && apk.versionName==target &&
                                code(apk)>code(installed) && signer(installed)!=null && signer(apk)==signer(installed)) {"Firma o versión incompatible"}
                            check(temp.renameTo(downloaded))
                            val uri=FileProvider.getUriForFile(activity,activity.packageName+".updates",downloaded)
                            intent=Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }finally{temp.delete()}
                    }
                }
                activity.runOnUiThread {
                    try {
                        intent?.let {activity.startActivity(it)}
                        reply.success(target)
                    } catch(e:Exception) {reply.error("install","Usa Downloader con el código 6109107.",null)}
                }
            } catch(e:Exception) {
                activity.runOnUiThread {reply.error("update","No se pudo verificar la actualización. Reintenta o usa Downloader 6109107.",null)}
            }
        }
    }
}
