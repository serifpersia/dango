import java.nio.file.Files
import java.security.MessageDigest
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val abiFlavors = mapOf("arm64" to "arm64-v8a", "armv7" to "armeabi-v7a")
val discordSdkAar = file("libs/discord_partner_sdk.aar")
val discordSdkEnabled = discordSdkAar.exists()

android {
    namespace = "com.serifpersia.dango.nativeapp"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        prefab = true
    }

    defaultConfig {
        applicationId = "com.serifpersia.dango.nativeapp"
        minSdk = maxOf(flutter.minSdkVersion, 26)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        externalNativeBuild {
            cmake {
                arguments.add("-DANDROID_STL=c++_static")
                arguments.add("-DDANGO_DISCORD_SDK=${if (discordSdkEnabled) "ON" else "OFF"}")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    flavorDimensions += "abi"
    productFlavors {
        abiFlavors.forEach { (flavor, abi) -> create(flavor) { dimension = "abi"; ndk { abiFilters.add(abi) } } }
    }

    packaging { jniLibs.useLegacyPackaging = true }

    sourceSets {
        abiFlavors.keys.forEach { flavor ->
            val ss = maybeCreate(flavor)
            ss.assets.srcDir(layout.buildDirectory.dir("generated/payload/$flavor/assets").get().asFile)
            ss.jniLibs.srcDir(layout.buildDirectory.dir("generated/nodeLib/$flavor").get().asFile)
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

val syncPayload = tasks.register("syncPayload") {
    val payloadDir = rootProject.projectDir.resolve("payload")
    val generatedPayloadDir = layout.buildDirectory.dir("generated/payload")
    doLast {
        val isRelease = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
        fun requirePresent(cond: Boolean, msg: String) {
            if (!cond) {
                if (isRelease) throw GradleException(msg)
                println("WARNING: $msg")
            }
        }
        val generatedRoot = generatedPayloadDir.get().asFile
        generatedRoot.deleteRecursively()
        generatedRoot.mkdirs()
        if (!payloadDir.exists()) {
            requirePresent(false, "Android payload missing at $payloadDir - fetch it first (build-native.bat android / fetch-termux-node.py)")
            return@doLast
        }
        val aliases = payloadDir.resolve("aliases.txt").takeIf { it.isFile }?.readLines()?.filter { it.isNotBlank() }.orEmpty()
        abiFlavors.forEach { (flavor, abi) ->
            val assetsDir = File(generatedRoot, "$flavor/assets")
            val payloadOut = File(assetsDir, "payload")
            payloadOut.mkdirs()
            val commonSrc = File(payloadDir, "common")
            if (commonSrc.exists()) {
                commonSrc.copyRecursively(File(payloadOut, "common"), overwrite = true)
                listOf("common/npm/docs", "common/npm/man").forEach { File(payloadOut, it).deleteRecursively() }
            }
            val serverSrc = rootProject.projectDir.resolve("../server_bundle")
            requirePresent(File(serverSrc, "dist/server.js").exists(), "server_bundle/dist/server.js missing - build the server bundle first (build-native.bat / build-native.sh)")
            if (serverSrc.exists()) serverSrc.copyRecursively(File(payloadOut, "server"), overwrite = true)
            val clientDist = rootProject.projectDir.resolve("../../client/dist")
            requirePresent(clientDist.exists(), "client/dist missing - build the web client first (pnpm --filter dango-client run build)")
            if (clientDist.exists()) clientDist.copyRecursively(File(payloadOut, "client/dist"), overwrite = true)
            val pkgJson = rootProject.projectDir.resolve("../../package.json")
            requirePresent(pkgJson.exists(), "Root package.json missing at $pkgJson")
            if (pkgJson.exists()) pkgJson.copyTo(File(payloadOut, "package.json"), overwrite = true)
            val aliasLines = aliases.filter { it.startsWith("$abi/") }.toMutableList()
            val libSrc = File(payloadDir, "$abi/lib")
            if (libSrc.exists()) {
                val libOut = File(payloadOut, "$abi/lib")
                libOut.mkdirs()
                val byHash = mutableMapOf<String, String>()
                libSrc.listFiles()?.filter { it.isFile }?.forEach { f ->
                    val md = MessageDigest.getInstance("MD5")
                    f.inputStream().use { ins ->
                        val buf = ByteArray(8192)
                        while (true) { val n = ins.read(buf); if (n < 0) break; md.update(buf, 0, n) }
                    }
                    val h = md.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
                    val canon = byHash[h]
                    if (canon == null) { f.copyTo(File(libOut, f.name), overwrite = true); byHash[h] = f.name }
                    else aliasLines += "$abi/lib/${f.name} $abi/lib/$canon"
                }
                val all = libOut.listFiles()?.filter { it.isFile }?.map { it.name }?.toMutableSet() ?: mutableSetOf()
                fun ensure(name: String, target: String) { if (name != target && name !in all) { aliasLines += "$abi/lib/$name $abi/lib/$target"; all += name } }
                libOut.listFiles()?.filter { it.isFile }?.forEach { f ->
                    val n = f.name
                    val soIdx = n.indexOf(".so.")
                    if (soIdx > 0) {
                        val base = n.substring(0, soIdx + 3)
                        ensure(base, n)
                        val maj = n.substring(soIdx + 4).substringBefore('.')
                        if (maj.all { it.isDigit() }) ensure("$base.$maj", n)
                    }
                    if (n.startsWith("libsqlite3.") && n.endsWith(".so")) { ensure("libsqlite3.so", n); ensure("libsqlite3.so.0", n) }
                }
            }
            File(payloadOut, "aliases.txt").writeText(aliasLines.distinct().joinToString("\n"))
            val files = payloadOut.walkTopDown().filter { (it.isFile || Files.isSymbolicLink(it.toPath())) && it.name != "manifest.txt" && !it.name.startsWith(".") }.map { "payload/" + it.relativeTo(payloadOut).path.replace('\\', '/') }.sorted().toList()
            File(payloadOut, "manifest.txt").writeText(files.joinToString("\n"))
        }
    }
}

val syncNodeBinary = tasks.register("syncNodeBinary") {
    dependsOn(syncPayload)
    val payloadDir = rootProject.projectDir.resolve("payload")
    val generatedNodeLibDir = layout.buildDirectory.dir("generated/nodeLib")
    doLast {
        val destDir = generatedNodeLibDir.get().asFile
        destDir.deleteRecursively(); destDir.mkdirs()
        var copied = 0
        abiFlavors.forEach { (flavor, abi) ->
            val nodeBin = File(payloadDir, "$abi/bin/node")
            if (nodeBin.exists()) {
                val targetDir = File(destDir, "$flavor/$abi")
                targetDir.mkdirs()
                nodeBin.copyTo(File(targetDir, "libnode.so"), overwrite = true)
                copied++
            }
        }
        val isRelease = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
        if (copied == 0) {
            val msg = "No Node binary found under $payloadDir (expected <abi>/bin/node) - fetch the Android payload first"
            if (isRelease) throw GradleException(msg)
            println("WARNING: $msg")
        }
    }
}

tasks.named("preBuild") { dependsOn(syncNodeBinary) }

androidComponents {
    onVariants { variant ->
        val flavor = variant.flavorName ?: return@onVariants
        val abi = abiFlavors[flavor] ?: return@onVariants
        (abiFlavors.values + listOf("x86", "x86_64")).filter { it != abi }.forEach { other ->
            variant.packaging.jniLibs.excludes.add("lib/$other/**")
        }
    }
}

android.applicationVariants.all {
    val variant = this
    variant.outputs.all {
        val output = this as com.android.build.gradle.internal.api.BaseVariantOutputImpl
        val abi = variant.productFlavors.firstOrNull()?.name?.let { abiFlavors[it] } ?: "all"
        output.outputFileName = "dango-native-android+${variant.versionName}+${abi}.apk"
    }
}

dependencies {
    if (discordSdkEnabled) implementation(files(discordSdkAar))
}

flutter {
    source = "../.."
}
