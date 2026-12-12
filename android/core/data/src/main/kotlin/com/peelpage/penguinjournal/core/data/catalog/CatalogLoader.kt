package com.peelpage.penguinjournal.core.data.catalog

import android.content.Context
import com.peelpage.penguinjournal.core.domain.catalog.CatalogFile
import com.peelpage.penguinjournal.core.domain.catalog.StickerItem
import com.peelpage.penguinjournal.core.domain.catalog.StickerPack
import com.peelpage.penguinjournal.core.domain.items.ShopItem
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
private data class ShopItemsWrapper(
    val items: List<ShopItem> = emptyList()
)

object CatalogLoader {
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    fun bundledPacks(context: Context): List<StickerPack> {
        val raw = runCatching {
            context.assets.open("seed/seed-catalog.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
        }.getOrNull() ?: return emptyList()

        return runCatching {
            json.decodeFromString<CatalogFile>(raw).packs.sortedWith(compareBy({ it.sortOrder }, { it.id }))
        }.getOrDefault(emptyList())
    }

    fun bundledItems(context: Context): List<ShopItem> {
        val assetFiles = runCatching {
            context.assets.list("seed")
                ?.filter { it.startsWith("seed-items-") && it.endsWith(".json") }
                ?.sorted()
                .orEmpty()
        }.getOrDefault(emptyList())

        val byId = LinkedHashMap<String, ShopItem>()
        for (fileName in assetFiles) {
            val raw = runCatching {
                context.assets.open("seed/$fileName").bufferedReader(Charsets.UTF_8).use { it.readText() }
            }.getOrNull() ?: continue
            val trimmed = raw.trim()
            val parsed = if (trimmed.startsWith("[")) {
                runCatching { json.decodeFromString<List<ShopItem>>(trimmed) }.getOrDefault(emptyList())
            } else {
                runCatching { json.decodeFromString<ShopItemsWrapper>(trimmed).items }.getOrDefault(emptyList())
            }
            for (item in parsed) {
                byId[item.id] = item
            }
        }
        return byId.values.sortedWith(compareBy({ it.sortOrder }, { it.id }))
    }

    fun mergePacks(bundled: List<StickerPack>, remote: List<StickerPack>?): List<StickerPack> {
        if (remote.isNullOrEmpty()) return bundled
        val bundledById = bundled.associateBy { it.id.lowercase() }
        val bundledBySlug = bundled.associateBy { it.slug }
        val matchedIds = HashSet<String>()
        val result = ArrayList<StickerPack>(bundled.size + remote.size)

        for (r in remote) {
            val local = bundledById[r.id.lowercase()] ?: bundledBySlug[r.slug]
            if (local != null) {
                matchedIds += local.id
                val mergedTitles = local.titleI18n.toMutableMap().apply {
                    r.titleI18n.forEach { (k, v) -> if (v.isNotBlank()) put(k, v) }
                }
                val mergedDescs = local.descriptionI18n.toMutableMap().apply {
                    r.descriptionI18n.forEach { (k, v) -> if (v.isNotBlank()) put(k, v) }
                }
                val itemByKey = LinkedHashMap<String, StickerItem>()
                local.items.forEach { itemByKey[it.itemKey] = it }
                r.items.forEach { itemByKey[it.itemKey] = it }
                val mergedItems = itemByKey.values.sortedWith(compareBy({ it.sortOrder }, { it.itemKey }))
                result += r.copy(
                    titleI18n = mergedTitles,
                    descriptionI18n = mergedDescs,
                    items = mergedItems
                )
            } else {
                result += r
            }
        }
        for (local in bundled) {
            if (!matchedIds.contains(local.id)) {
                result += local
            }
        }
        return result.sortedWith(compareBy({ it.sortOrder }, { it.id }))
    }

    fun mergeItems(bundled: List<ShopItem>, remote: List<ShopItem>?): List<ShopItem> {
        if (remote.isNullOrEmpty()) return bundled
        val byId = LinkedHashMap<String, ShopItem>()
        bundled.forEach { byId[it.id] = it }
        remote.forEach { byId[it.id] = it }
        return byId.values.sortedWith(compareBy({ it.sortOrder }, { it.id }))
    }
}
