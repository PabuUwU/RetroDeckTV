package dev.retrodecktv.app

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.DataInputStream
import java.io.DataOutputStream
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import java.util.concurrent.ConcurrentLinkedQueue
import android.util.AtomicFile
import java.util.concurrent.Executors
import java.util.concurrent.locks.LockSupport
import kotlin.math.roundToInt

class Emulator(private val registry: TextureRegistry, private val root: File, private val cores:Cores) {
    private external fun open(path: String, library: String, surface: Surface): DoubleArray?
    private external fun runFrame(keys: IntArray, pen: Int, audio: ShortArray): Int
    private external fun close()
    private external fun snapshot(ram:Boolean): ByteArray?
    private external fun restore(data:ByteArray,ram:Boolean): Boolean
    private external fun change(command:String)
    private external fun probe():IntArray
    private val commands=ConcurrentLinkedQueue<Pair<String,MethodChannel.Result>>()
    @Volatile private var frozen=false

    fun issue(action:String,reply:MethodChannel.Result) {
        if (!active || commands.size>=6) reply.error("busy","Juego no disponible",null)
        else commands.add(action to reply)
    }

    // Imported snapshots go into native core parsers. Only accept our TV's own exports.
    private fun signature(rom:File,bytes:ByteArray):ByteArray {
        val key=File(root,"snapshot.key")
        if(!key.exists()) {
            val temp=File(root,"snapshot.key.tmp")
            temp.writeBytes(ByteArray(32).also { java.security.SecureRandom().nextBytes(it) })
            check(temp.renameTo(key))
        }
        val mac=javax.crypto.Mac.getInstance("HmacSHA256")
        mac.init(javax.crypto.spec.SecretKeySpec(key.readBytes(),"HmacSHA256"))
        mac.update(rom.name.toByteArray())
        return mac.doFinal(bytes)
    }
    private fun save(rom:File,slot:String) {
        val bytes=snapshot(slot=="ram") ?: error("Este núcleo no ofrece ese guardado")
        val file=File(root,rom.name+"."+slot)
        require(root.usableSpace > bytes.size+24L*1024*1024) {"Espacio insuficiente"}
        val atomic=AtomicFile(file)
        val tag=signature(rom,bytes)
        val stream=atomic.startWrite()
        try {
            val gzip=GZIPOutputStream(stream,32768)
            val out=DataOutputStream(gzip)
            out.writeUTF("RetroDeck/1/"+rom.name)
            out.writeInt(bytes.size)
            out.write(bytes)
            out.write(tag)
            gzip.finish()
            gzip.flush()
            atomic.finishWrite(stream)
        } catch(e:Exception) {
            atomic.failWrite(stream)
            throw e
        }
    }

    private fun loadSlot(rom:File,slot:String) {
        val file=File(root,rom.name+"."+slot)
        require(file.exists()) {"Todavía no hay un guardado en esa ranura"}
        DataInputStream(GZIPInputStream(AtomicFile(file).openRead(),32768)).use {
            require(it.readUTF()=="RetroDeck/1/"+rom.name) {"El archivo pertenece a otro juego"}
            val n=it.readInt()
            require(n in 1..(32 shl 20)) {"Tamaño no válido"}
            val bytes=ByteArray(n)
            it.readFully(bytes)
            val tag=ByteArray(32)
            it.readFully(tag)
            require(java.security.MessageDigest.isEqual(tag,signature(rom,bytes))) {"Usa un archivo exportado por esta TV"}
            require(it.read()==-1 && restore(bytes,slot=="ram")) {"Guardado incompatible"}
        }
    }

    private fun execute(rom:File,action:String):String = when(action) {
        "pause" -> { frozen=true; "En pausa" }
        "resume" -> { frozen=false; "En juego" }
        "reset" -> { change("reset"); "Juego reiniciado" }
        "save" -> { save(rom,"manual"); "Estado guardado" }
        "load","auto","import" -> {
            try {
                loadSlot(rom,if(action=="load") "manual" else action)
            } finally {
                if(action=="import") File(root,rom.name+".import").delete()
            }
            "Estado cargado"
        }
        "probe" -> probe().joinToString(",")
        "clear" -> {change(""); "Trucos desactivados"}
        else -> {
            require(action.matches(Regex("cheat:[A-Fa-f0-9 +:-]{2,96}"))) {"Código no válido"}
            change(action.substringAfter(':'))
            "Código enviado. El resultado depende del núcleo"
        }
    }
    private fun process(rom:File){
        val (action,reply)=commands.poll() ?: return
        try {
            val value=execute(rom,action)
            main.post {reply.success(value)}
        } catch(e:Exception) {
            main.post {reply.error("game",e.message ?: "Operación fallida",null)}
        }
    }

    companion object {
        // A core owns global state. Even during activity recreation, teardown
        // must complete before a second session can enter retro_init.
        private val worker = Executors.newSingleThreadExecutor()
    }

    private val main = Handler(Looper.getMainLooper())
    @Volatile private var generation = 0
    @Volatile private var keys = IntArray(9)
    @Volatile var pen = 0
    @Volatile var paused = false
    @Volatile var waitForPad = false
    private var active = false

    fun input(value: IntArray) { if(value.size==9) keys = value }
    private fun rejectPending() {
        while(true) {
            val command=commands.poll() ?: break
            command.second.error("stop","Juego cerrado",null)
        }
    }
    fun stop() {
        rejectPending()
        generation++
        active = false
        keys = IntArray(9)
        pen = 0
    }

    fun play(name: String, result: MethodChannel.Result) {
        val rom = File(root,name)
        val lib = when(rom.extension) {
            "sfc","smc" -> "snes9x"
            "nes" -> "nestopia"
            "gb","gbc" -> "gambatte"
            "gba" -> "mgba"
            "nds" -> "desmume2015"
            "z64","v64","n64" -> "mupen64plus_next_gles3"
            "3ds","cci","cxi","3dsx" -> if (android.os.Process.is64Bit()) "citra" else null
            else -> null
        }
        if (lib == null || rom.canonicalFile.parentFile != root.canonicalFile) {
            result.error("unavailable","Sistema incompatible con este dispositivo.",null)
            return
        }
        if (active || !rom.isFile) {
            result.error("unavailable", "No se puede abrir la ROM.", null)
            return
        }
        val id = ++generation
        active = true
        frozen=false
        val texture = registry.createSurfaceTexture()
        texture.surfaceTexture().setDefaultBufferSize(256, 224)
        val surface = Surface(texture.surfaceTexture())
        worker.execute {
            var loaded = false
            var started = false
            var failure="No se pudo abrir $lib. Comprueba la ROM."
            var track: AudioTrack? = null
            try {
                System.loadLibrary("deck")
                val location=try {cores.resolve(lib)} catch(e:Exception) {
                    failure=if(e is java.io.IOException) "No se pudo descargar $lib. Revisa Internet y el espacio disponible." else e.message ?: "Núcleo no disponible"
                    throw e
                }
                if(id!=generation) return@execute
                val timing = open(rom.absolutePath, location, surface) ?: error("ROM incompatible")
                loaded = true
                runCatching {loadSlot(rom,"ram")}
                val period = (1e9 / timing[0]).toLong()
                track = audioTrack(timing[1].roundToInt())
                val audio = ShortArray(8192)
                var next = System.nanoTime()
                var nextRam=next+60_000_000_000L
                var suspended=false
                while (id == generation) {
                    if(started && commands.isNotEmpty()) process(rom)
                    if(started && paused && !suspended) {
                        runCatching {save(rom,"ram")}
                        runCatching {save(rom,"auto")}
                    }
                    suspended=paused
                    if (paused || (started && (waitForPad || frozen))) {
                        LockSupport.parkNanos(16_000_000)
                        next = System.nanoTime()
                        continue
                    }
                    if(System.nanoTime()>nextRam) {
                        runCatching {save(rom,"ram")}
                        nextRam=System.nanoTime()+60_000_000_000L
                    }
                    val count = runFrame(keys, pen, audio)
                    if (!started) {
                        started = true
                        main.post { result.success(listOf(texture.id(),timing[2])) }
                    }
                    if (count > 0) track?.write(audio, 0, count, AudioTrack.WRITE_NON_BLOCKING)
                    next += period
                    val remaining = next - System.nanoTime()
                    if (remaining > 0) LockSupport.parkNanos(remaining)
                    if (remaining < -period * 2) next = System.nanoTime()
                }
            } catch (e: Throwable) {
                android.util.Log.e("RetroDeck", "Emulador", e)
            } finally {
                track?.release()
                if(started) {
                    runCatching {save(rom,"ram")}
                    runCatching {save(rom,"auto")}.onFailure {android.util.Log.w("RetroDeck","Auto: "+it.message)}
                }
                if (loaded) close()
                surface.release()
                main.post {
                    if (id == generation) {active = false; rejectPending()}
                    texture.release()
                    if (!started) result.error("core", failure, null)
                }
            }
        }
    }

    private fun audioTrack(rate: Int): AudioTrack? = runCatching {
        val channels = AudioFormat.CHANNEL_OUT_STEREO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate)
                .setChannelMask(channels).setEncoding(pcm).build())
            .setBufferSizeInBytes(maxOf(8192, AudioTrack.getMinBufferSize(rate, channels, pcm)))
            .build().apply { play() }
    }.getOrNull()
}
