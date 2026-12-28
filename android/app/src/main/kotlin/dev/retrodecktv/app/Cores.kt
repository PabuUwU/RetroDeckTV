package dev.retrodecktv.app

import android.content.Context
import android.util.Base64
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.math.BigInteger
import java.net.URL
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.util.zip.ZipInputStream
import javax.net.ssl.HttpsURLConnection

internal fun <T> fetch(url:String, follow:Boolean=false, read:(InputStream)->T):T {
    val conn=URL(url).openConnection() as HttpsURLConnection
    conn.connectTimeout=12000
    conn.readTimeout=30000
    conn.instanceFollowRedirects=follow
    conn.setRequestProperty("User-Agent","RetroDeckTV/Android")
    try {
        check(conn.responseCode==200) {"Servidor no disponible (HTTP ${conn.responseCode})"}
        return conn.inputStream.buffered().use(read)
    } finally { conn.disconnect() }
}

internal fun InputStream.copyLimited(output:OutputStream, limit:Long):Long {
    val buf=ByteArray(65536)
    var total=0L
    while(true){
        val count=read(buf)
        if(count<0) return total
        total+=count
        require(total<=limit) {"Descarga demasiado grande"}
        output.write(buf,0,count)
    }
}

internal fun File.sha256():ByteArray {
    val hash=MessageDigest.getInstance("SHA-256")
    inputStream().use { input ->
        val block=ByteArray(65536)
        while(true) {
            val n=input.read(block)
            if(n<0)break
            hash.update(block,0,n)
        }
    }
    return hash.digest()
}

class Cores(private val context:Context) {
    // Libretro Android buildbot, production key d28989b6af403a92.
    // https://github.com/libretro/RetroArch/blob/master/core_signing_keys.h
    private val spki="MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE9TR0iwCclC7HapraV4ZrA8R2iqq+tsKd4Dm9EsRAXBVkRUqUsvvpT+iuSGBqYplhNgUI0Lh7N+jH0zQ8bqFeKw=="
    // A device may advertise multiple 64-bit ABIs. Match the loaded JNI bridge.
    private external fun processAbi():String
    private val abi by lazy { processAbi() }
    private val dir by lazy { File(context.noBackupFilesDir,"cores/$abi") }

    // RACSIG01 carries fixed-width r and s. Android's ECDSA provider takes DER.
    private fun valid(file:File,name:String,record:ByteArray):Boolean {
        val n=57+name.length
        if(!file.isFile || record.size!=n+64 || String(record,0,8,Charsets.US_ASCII)!="RACSIG01" ||
            record[56].toInt()!=name.length || String(record,57,name.length,Charsets.US_ASCII)!=name ||
            !record.copyOfRange(24,56).contentEquals(file.sha256())) return false
        fun integer(pos:Int):ByteArray {
            val bytes=BigInteger(1,record.copyOfRange(pos,pos+32)).toByteArray()
            return byteArrayOf(2,bytes.size.toByte())+bytes
        }
        val pair=integer(n)+integer(n+32)
        val key=KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(Base64.decode(spki,Base64.DEFAULT)))
        val verifier=Signature.getInstance("SHA256withECDSA")
        verifier.initVerify(key)
        verifier.update(record,0,n)
        return verifier.verify(byteArrayOf(48,pair.size.toByte())+pair)
    }

    fun resolve(core:String):String {
        require(core in setOf("snes9x","nestopia","gambatte","mgba","desmume2015","mupen64plus_next_gles3","citra"))
        dir.mkdirs()
        val file=File(dir,"lib$core.so")
        val sig=File(dir,"$core.sig")
        val name="${core}_libretro_android.so"
        if(sig.isFile && sig.length()<512 && valid(file,name,sig.readBytes())) return file.path
        val base="https://buildbot.libretro.com/nightly/android/latest/$abi/$name"
        val tmp=File.createTempFile("download-", ".part",dir)
        try {
            val record=fetch("$base.sig"){input->
                val out=java.io.ByteArrayOutputStream()
                input.copyLimited(out,512)
                out.toByteArray()
            }
            fetch("$base.zip"){input->
                ZipInputStream(input).use { zip ->
                    check(zip.nextEntry?.name==name) {"Archivo de núcleo inesperado"}
                    tmp.outputStream().use { out ->
                        check(tmp.setReadOnly())
                        zip.copyLimited(out,96L shl 20)
                    }
                }
            }
            check(valid(tmp,name,record)) {"Firma de Libretro no válida. Reintenta más tarde o actualiza RetroDeck TV."}
            check(tmp.renameTo(file))
            sig.writeBytes(record)
            return file.path
        } finally {tmp.delete()}
    }
}
