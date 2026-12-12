import com.android.build.api.variant.LibraryAndroidComponentsExtension
import org.gradle.api.DefaultTask
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.tasks.InputDirectory
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.kotlin.dsl.configure
import org.gradle.kotlin.dsl.register
import java.io.File

abstract class SyncSharedAssetsTask : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sharedInputDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputAssetsDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputResDir: DirectoryProperty

    @TaskAction
    fun sync() {
        val srcRoot = sharedInputDir.get().asFile
        val dstAssets = outputAssetsDir.get().asFile
        val dstRes = outputResDir.get().asFile

        dstAssets.deleteRecursively()
        dstRes.deleteRecursively()
        dstAssets.mkdirs()
        dstRes.mkdirs()

        listOf("seed", "copy", "fonts", "sounds", "artwork").forEach { sub ->
            val srcSub = File(srcRoot, sub)
            if (srcSub.isDirectory) {
                val targetSub = File(dstAssets, sub)
                targetSub.mkdirs()
                srcSub.listFiles()
                    ?.filter { it.isFile && !it.name.startsWith(".") }
                    ?.forEach { file ->
                        file.inputStream().use { input ->
                            File(targetSub, file.name).outputStream().use { output ->
                                input.copyTo(output)
                            }
                        }
                    }
            }
        }

        val colorsJson = File(srcRoot, "colors.json")
        if (colorsJson.isFile) {
            colorsJson.inputStream().use { input ->
                File(dstAssets, "colors.json").outputStream().use { output ->
                    input.copyTo(output)
                }
            }
        }

        val appIcon = File(srcRoot, "artwork/AppIcon.png")
        if (appIcon.isFile) {
            val nodpi = File(dstRes, "drawable-nodpi").apply { mkdirs() }
            appIcon.inputStream().use { input ->
                File(nodpi, "ic_launcher_app.png").outputStream().use { output ->
                    input.copyTo(output)
                }
            }
        }

        val langs = mapOf(
            "en" to "values",
            "ja" to "values-ja",
            "ko" to "values-ko",
            "de" to "values-de",
            "fr" to "values-fr",
            "es" to "values-es",
            "zh" to "values-zh"
        )
        langs.forEach { (_, folder) ->
            val dir = File(dstRes, folder).apply { mkdirs() }
            File(dir, "strings.xml").writeText(
                """
                <?xml version="1.0" encoding="utf-8"?>
                <resources>
                    <string name="app_name">PeelPage</string>
                </resources>
                """.trimIndent()
            )
        }
    }
}

class PeelSharedAssetsPlugin : Plugin<Project> {
    override fun apply(target: Project) = with(target) {
        val syncAssetsTask = tasks.register<SyncSharedAssetsTask>("syncSharedAssets") {
            sharedInputDir.set(rootProject.file("../shared"))
            outputAssetsDir.set(layout.buildDirectory.dir("generated/sharedAssets"))
            outputResDir.set(layout.buildDirectory.dir("generated/sharedRes"))
        }

        extensions.configure<LibraryAndroidComponentsExtension> {
            onVariants { variant ->
                variant.sources.assets?.addGeneratedSourceDirectory(
                    syncAssetsTask,
                    SyncSharedAssetsTask::outputAssetsDir
                )
                variant.sources.res?.addGeneratedSourceDirectory(
                    syncAssetsTask,
                    SyncSharedAssetsTask::outputResDir
                )
            }
        }
    }
}
