package dev.retrodecktv.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.InputStream
import java.util.zip.ZipFile

class Importer(private val context:Context) {
    private val extensions=setOf("nes","sfc","smc","gb","gbc","gba","n64","v64","z64","nds","3ds","cci","cxi","3dsx")
    private val dir=File(context.cacheDir,"uploads").apply { mkdirs() }
    private val temporary=mutableListOf<File>()
    private var remaining=5L*1024*1024*1024
    private var rom:File?=null
    private var image:File?=null
    private var title=""

    fun read(uri:Uri,coverOnly:Boolean):Map<String,String?> {
        val resolver=context.contentResolver
        val name=resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
            if(it.moveToFirst()) it.getString(0) else null
        } ?: "archivo"
        val ext=name.substringAfterLast('.',"").lowercase()
        var complete=false
        try {
            val stream=resolver.openInputStream(uri) ?: error("No se pudo abrir el archivo")
            stream.use {
                when {
                    coverOnly -> cover(copy(it,"img",20L shl 20))
                    ext=="zip" -> zip(copy(it,"zip",remaining),0)
                    ext in extensions -> game(it,name,ext)
                    else -> error("Formato no compatible. Usa una ROM o un ZIP.")
                }
            }
            require(coverOnly || rom!=null) {"El ZIP no contiene una ROM compatible"}
            complete=true
            return mapOf("title" to title, "path" to rom?.path, "cover" to image?.path)
        } finally {
            temporary.filterNot {complete && (it==rom || it==image)}.forEach {it.delete()}
        }
    }

    private fun temp(ext:String)=File.createTempFile("deck-",".$ext",dir).also{temporary.add(it)}

    private fun copy(input:InputStream,ext:String,limit:Long):File {
        val out=temp(ext)
        val buf=ByteArray(65536)
        var total=0L
        out.outputStream().use { dest ->
            while(true){
                val n=input.read(buf)
                if (n<0) break
                total+=n
                remaining-=n
                require(total<=limit && remaining>=0 && (total%4194304L!=0L || dir.usableSpace>33554432L)) {"Archivo demasiado grande o espacio insuficiente"}
                dest.write(buf,0,n)
            }
        }
        return out
    }

    private fun zip(file:File,depth:Int) {
        ZipFile(file).use { z ->
            require(z.size()<=512) {"ZIP con demasiadas entradas"}
            val entries=z.entries().asSequence().filterNot {it.isDirectory || it.name.startsWith("__MACOSX/")}.toList()
            val games=entries.filter {it.name.substringAfterLast('.').lowercase() in extensions}
            require(games.size<=1) {"Usa un ZIP por juego"}
            if(games.size==1){
                val entry=games.single()
                z.getInputStream(entry).use {game(it,entry.name.substringAfterLast('/'),entry.name.substringAfterLast('.').lowercase())}
            } else if(depth==0){
                val nested=entries.filter {it.name.endsWith(".zip",true)}
                require(nested.size==1) {"Elige un ZIP con una sola ROM"}
                z.getInputStream(nested.single()).use {zip(copy(it,"zip",remaining),depth+1)}
            }
            val art=entries.filter {it.name.substringAfterLast('.').lowercase() in setOf("png","jpg","jpeg","webp")}
            val selected=art.firstOrNull {it.name.contains("cover",true) || it.name.contains("portada",true)} ?: art.singleOrNull()
            if(selected!=null && image==null) z.getInputStream(selected).use {cover(copy(it,"img",20L shl 20))}
        }
    }

    private fun game(input:InputStream,name:String,ext:String) {
        val limit=when(ext) {
            "3ds","cci","cxi","3dsx" -> 4L shl 30
            "nds" -> 512L shl 20
            "z64","v64","n64" -> 64L shl 20
            else -> 32L shl 20
        }
        rom=copy(input,ext,limit)
        title=name.substringBeforeLast('.').substringBefore(" (").substringBefore(" [").trim().take(80)
    }

    private fun cover(source:File) {
        val opts=BitmapFactory.Options().apply {inJustDecodeBounds=true}
        BitmapFactory.decodeFile(source.path,opts)
        require(opts.outWidth>0 && opts.outHeight>0) {"Carátula inválida"}
        opts.inJustDecodeBounds=false
        while(maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize.coerceAtLeast(1)>960) {
            opts.inSampleSize=opts.inSampleSize.coerceAtLeast(1)*2
        }
        val bitmap=BitmapFactory.decodeFile(source.path,opts) ?: error("No se pudo abrir la carátula")
        val jpg=temp("jpg")
        jpg.outputStream().use {require(bitmap.compress(Bitmap.CompressFormat.JPEG,90,it))}
        bitmap.recycle()
        image=jpg
    }
}
