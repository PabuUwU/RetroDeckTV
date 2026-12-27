package dev.retrodecktv.app

import android.app.UiModeManager
import android.content.res.Configuration
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.speech.tts.TextToSpeech
import java.io.File

class MainActivity : FlutterActivity() {
    private var emulator: Emulator? = null
    private var pending: MethodChannel.Result? = null

    private var speaker:TextToSpeech?=null
    private var voiceReady=false
    private val exchange get()=File(cacheDir,"transfer.rds")

    private fun speak(label:String){
        if (speaker==null) {
            speaker=TextToSpeech(this){ status ->
                val engine=speaker ?: return@TextToSpeech
                if(status==TextToSpeech.SUCCESS) {
                    val voice=engine.voices?.firstOrNull { it.locale.language=="es" && !it.isNetworkConnectionRequired }
                    if(voice!=null) {
                        engine.voice=voice
                        engine.setSpeechRate(1.35f)
                        voiceReady=true
                        speak(label)
                    } else android.widget.Toast.makeText(this,"Instala una voz local en español",android.widget.Toast.LENGTH_LONG).show()
                }
            }
        } else if(voiceReady) speaker?.speak(label,TextToSpeech.QUEUE_FLUSH,null,"key")
    }

    @Suppress("DEPRECATION")
    private fun pulse(index:Int) {
        if(android.provider.Settings.System.getInt(contentResolver,android.provider.Settings.System.HAPTIC_FEEDBACK_ENABLED,1)==0) return
        val vibrator=getSystemService(android.os.Vibrator::class.java) ?: return
        // Duration and rhythm are usable even on phones without amplitude control.
        val pattern=when(index){
            7 -> longArrayOf(0,13)
            6 -> longArrayOf(0,8,35,8)
            8 -> longArrayOf(0,28)
            9 -> longArrayOf(0,18,32,7)
            10,11 -> longArrayOf(0,7,24,15)
            4,5 -> longArrayOf(0,10,32,10,32,10)
            else -> longArrayOf(0,6)
        }
        val attrs=android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()
        if(android.os.Build.VERSION.SDK_INT>=26) vibrator.vibrate(android.os.VibrationEffect.createWaveform(pattern,-1),attrs)
        else vibrator.vibrate(pattern,-1,attrs)
    }
    override fun onActivityResult(requestCode:Int, resultCode:Int, data:Intent?) {
        if (requestCode in 53..54) {
            val reply=pending ?: return
            pending=null
            val uri=data?.data
            if(resultCode!=RESULT_OK || uri==null) { reply.success(false); return }
            Thread {
                try {
                    if(requestCode==53) {
                        exchange.inputStream().use { src -> requireNotNull(contentResolver.openOutputStream(uri,"wt")).use {src.copyTo(it)} }
                    } else {
                        requireNotNull(contentResolver.openInputStream(uri)).use { src ->
                            exchange.outputStream().use { dst ->
                                val buf=ByteArray(65536)
                                var size=0
                                while(true){
                                    val n=src.read(buf)
                                    if(n<0) break
                                    size+=n
                                    require(size<=34*1024*1024)
                                    dst.write(buf,0,n)
                                }
                            }
                        }
                    }
                    runOnUiThread {reply.success(true)}
                }catch(e:Exception){runOnUiThread {reply.error("io","Archivo no disponible o demasiado grande",null)}}
            }.start()
            return
        }
        if (requestCode != 51 && requestCode != 52) {
            super.onActivityResult(requestCode,resultCode,data)
            return
        }
        val result=pending ?: return
        pending=null
        if (resultCode != RESULT_OK || data==null) {result.success(null);return}
        val clip=data.clipData
        val uris=if(clip!=null) List(clip.itemCount){ clip.getItemAt(it).uri } else listOfNotNull(data.data)
        Thread {
            try {
                require(uris.size in 1..12) {"Selecciona entre 1 y 12 archivos"}
                val imports=uris.map { Importer(this).read(it,requestCode==52) }
                runOnUiThread {result.success(imports)}
            } catch(e:Exception){
                runOnUiThread {result.error("file", e.message ?: "No se pudo leer el archivo", null)}
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val core = Emulator(flutterEngine.renderer, filesDir,Cores(this))
        emulator = core
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retrodeck/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "haptics" -> {
                        val prefs = getSharedPreferences("controller", MODE_PRIVATE)
                        val enabled = call.arguments as? Boolean
                        if (enabled != null) prefs.edit().putBoolean("haptics",enabled).apply()
                        result.success(prefs.getBoolean("haptics", true))
                    }
                    "update" -> Updates.run(this,call.arguments as String,result)
                    "pulse" -> {pulse(call.arguments as Int);result.success(null)}
                    "speak" -> {speak(call.arguments as String);result.success(null)}
                    "controls" -> {
                        val pref=getSharedPreferences("controller",MODE_PRIVATE)
                        val key=call.argument<String>("key")!!
                        call.argument<String>("value")?.let {pref.edit().putString(key,it).apply()}
                        result.success(pref.getString(key,null))
                    }
                    "cache" -> {
                        val list=File(cacheDir,"uploads").listFiles()?.filter {it.isFile && it.name.startsWith("deck-")}.orEmpty()+exchange
                        if(call.arguments==true) list.forEach {it.delete()}
                        result.success(list.sumOf { it.length() })
                    }
                    "exchange" -> result.success(exchange.path)
                    "document" -> {
                        if(pending!=null){result.error("busy","Selector abierto",null);return@setMethodCallHandler}
                        val name=call.arguments as? String
                        pending=result
                        try {
                            val intent=Intent(if(name!=null) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE).setType(if(name!=null) "application/octet-stream" else "*/*")
                            if(name!=null) intent.putExtra(Intent.EXTRA_TITLE,name)
                            startActivityForResult(intent,if(name!=null) 53 else 54)
                        } catch(e:Exception){pending=null;result.error("picker","No hay selector de documentos",null)}
                    }
                    "action" -> core.issue(call.arguments as String,result)
                    "isTv" -> result.success(
                        getSystemService(UiModeManager::class.java).currentModeType ==
                            Configuration.UI_MODE_TYPE_TELEVISION ||
                            packageManager.hasSystemFeature("android.software.leanback")
                    )
                    "emulator" -> result.success(android.os.Build.HARDWARE in listOf("ranchu", "goldfish"))
                    "waitForPad" -> { core.waitForPad = call.arguments == true; result.success(null) }
                    "directory" -> result.success(filesDir.absolutePath)
                    "is64" -> result.success(android.os.Process.is64Bit())
                    "pick" -> {
                        val cover=call.arguments==true
                        if (pending!=null) { result.error("busy","Selector abierto",null);return@setMethodCallHandler }
                        pending=result
                        try {
                            val intent=Intent(Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType(if(cover) "image/*" else "*/*")
                                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,!cover)
                            startActivityForResult(intent,if(cover) 52 else 51)
                        } catch(e:Exception) {pending=null;result.error("picker","No se encontró el selector de archivos",null)}
                    }
                    "pen" -> {core.pen=call.arguments as Int;result.success(null)}
                    "awake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    "start" -> core.play(call.arguments as String,result)
                    "keys" -> { core.input(call.arguments as IntArray); result.success(null) }
                    "stop" -> { core.stop(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onPause() {
        emulator?.paused = true
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        emulator?.paused = false
    }

    override fun onDestroy() {
        speaker?.shutdown()
        emulator?.stop()
        super.onDestroy()
    }
}
