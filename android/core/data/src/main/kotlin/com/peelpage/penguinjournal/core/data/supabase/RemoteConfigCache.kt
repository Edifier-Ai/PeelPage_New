package com.peelpage.penguinjournal.core.data.supabase

import android.content.Context
import com.peelpage.penguinjournal.core.domain.catalog.JournalTemplate
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File

class RemoteConfigCache(context: Context) {
    private val cacheDir = File(context.applicationContext.cacheDir, "peel_remote_cache").apply { mkdirs() }
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }

    fun loadPacks(): List<StickerPack>? = readJson(FILE_PACKS)
    fun savePacks(packs: List<StickerPack>) = writeJson(FILE_PACKS, packs)

    fun loadItems(): List<ShopItem>? = readJson(FILE_ITEMS)
    fun saveItems(items: List<ShopItem>) = writeJson(FILE_ITEMS, items)

    fun loadConfigBundle(): RemoteConfigBundle? = readJson(FILE_CONFIG_BUNDLE)
    fun saveConfigBundle(bundle: RemoteConfigBundle) = writeJson(FILE_CONFIG_BUNDLE, bundle)

    fun loadTemplates(): List<JournalTemplate>? = readJson(FILE_TEMPLATES)
    fun saveTemplates(templates: List<JournalTemplate>) = writeJson(FILE_TEMPLATES, templates)
    fun clearTemplates() {
        File(cacheDir, FILE_TEMPLATES).delete()
    }

    fun loadSeasonalSnapshot(): RemoteSeasonalEventSnapshot? = readJson(FILE_SEASONAL)
    fun saveSeasonalSnapshot(snapshot: RemoteSeasonalEventSnapshot) = writeJson(FILE_SEASONAL, snapshot)

    private inline fun <reified T> readJson(fileName: String): T? {
        val file = File(cacheDir, fileName)
        if (!file.isFile) return null
        return runCatching { json.decodeFromString<T>(file.readText()) }.getOrNull()
    }

    private inline fun <reified T> writeJson(fileName: String, value: T) {
        runCatching {
            File(cacheDir, fileName).writeText(json.encodeToString(value))
        }
    }

    companion object {
        private const val FILE_PACKS = "remote_packs.json"
        private const val FILE_ITEMS = "remote_items.json"
        private const val FILE_CONFIG_BUNDLE = "remote_config_bundle.json"
        private const val FILE_TEMPLATES = "remote_templates.json"
        private const val FILE_SEASONAL = "remote_seasonal.json"
    }
}
