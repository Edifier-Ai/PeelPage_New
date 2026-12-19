package com.peelpage.penguinjournal.core.data.db

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class RoomSchemaExportTest {
    @Test
    fun journalDatabaseBaselineSchemaV1ExistsAndMatchesExpectedEntities() {
        val schemaFile = locateSchemaFile("com.peelpage.penguinjournal.core.data.db.JournalDatabase/1.json")
        assertNotNull(
            "JournalDatabase v1 schema JSON missing from workingDir=${File(".").absolutePath}",
            schemaFile
        )

        val root = Json.parseToJsonElement(schemaFile!!.readText(Charsets.UTF_8)).jsonObject
        assertEquals(1, root.getValue("formatVersion").jsonPrimitive.int)

        val db = root.getValue("database").jsonObject
        assertEquals(1, db.getValue("version").jsonPrimitive.int)
        val identityHash = db.getValue("identityHash").jsonPrimitive.content
        assertTrue("identityHash must be non-blank", identityHash.isNotBlank())

        val entities = db.getValue("entities").jsonArray.associateBy {
            it.jsonObject.getValue("tableName").jsonPrimitive.content
        }
        assertEquals(
            setOf("journal_folders", "journal_entries", "journal_attachments", "sticker_jar_records"),
            entities.keys
        )

        val entryColumns = entities.getValue("journal_entries").jsonObject
            .getValue("fields").jsonArray
            .map { it.jsonObject.getValue("columnName").jsonPrimitive.content }
            .toSet()
        assertTrue(
            entryColumns.containsAll(
                setOf("id", "entryDateKey", "title", "bodyText", "canvasLayoutJSON", "isDeletedSoft", "folderId")
            )
        )

        val attachmentFks = entities.getValue("journal_attachments").jsonObject
            .getValue("foreignKeys").jsonArray
        assertEquals(1, attachmentFks.size)
        val fk = attachmentFks.first().jsonObject
        assertEquals("journal_entries", fk.getValue("table").jsonPrimitive.content)
        assertEquals("CASCADE", fk.getValue("onDelete").jsonPrimitive.content)
    }

    @Test
    fun commerceDatabaseBaselineSchemaV1ExistsAndMatchesExpectedEntities() {
        val schemaFile = locateSchemaFile("com.peelpage.penguinjournal.core.data.db.CommerceDatabase/1.json")
        assertNotNull(
            "CommerceDatabase v1 schema JSON missing from workingDir=${File(".").absolutePath}",
            schemaFile
        )

        val root = Json.parseToJsonElement(schemaFile!!.readText(Charsets.UTF_8)).jsonObject
        assertEquals(1, root.getValue("formatVersion").jsonPrimitive.int)

        val db = root.getValue("database").jsonObject
        assertEquals(1, db.getValue("version").jsonPrimitive.int)
        val identityHash = db.getValue("identityHash").jsonPrimitive.content
        assertTrue("identityHash must be non-blank", identityHash.isNotBlank())

        val entities = db.getValue("entities").jsonArray.associateBy {
            it.jsonObject.getValue("tableName").jsonPrimitive.content
        }
        assertEquals(
            setOf("commerce_profile", "owned_packs", "owned_items", "fish_ledger"),
            entities.keys
        )

        val profileColumns = entities.getValue("commerce_profile").jsonObject
            .getValue("fields").jsonArray
            .map { it.jsonObject.getValue("columnName").jsonPrimitive.content }
            .toSet()
        assertTrue(
            profileColumns.containsAll(
                setOf("id", "revenuecatAppUserId", "authSub", "displayCode", "isProFlag", "proSource", "fishBalance")
            )
        )

        val ownedPacksPk = entities.getValue("owned_packs").jsonObject
            .getValue("primaryKey").jsonObject
            .getValue("columnNames").jsonArray
            .map { it.jsonPrimitive.content }
        assertEquals(listOf("userId", "packID"), ownedPacksPk)

        val ownedItemsPk = entities.getValue("owned_items").jsonObject
            .getValue("primaryKey").jsonObject
            .getValue("columnNames").jsonArray
            .map { it.jsonPrimitive.content }
        assertEquals(listOf("userId", "itemID"), ownedItemsPk)

        val ledgerPk = entities.getValue("fish_ledger").jsonObject
            .getValue("primaryKey").jsonObject
            .getValue("columnNames").jsonArray
            .map { it.jsonPrimitive.content }
        assertEquals(listOf("idempotencyKey"), ledgerPk)
    }

    private fun locateSchemaFile(relativePath: String): File? {
        val candidates = listOf(
            File("schemas/$relativePath"),
            File("core/data/schemas/$relativePath"),
            File("android/core/data/schemas/$relativePath")
        )
        return candidates.firstOrNull { it.isFile }
    }
}
