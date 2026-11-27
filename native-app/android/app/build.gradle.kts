plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val abiFlavors = mapOf("arm64" to "arm64-v8a", "armv7" to "armeabi-v7a")

android {
    namespace = "com.serifpersia.dango.nativeapp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.serifpersia.dango.nativeapp"
        minSdk = maxOf(flutter.minSdkVersion, 26)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "abi"
    productFlavors {
        abiFlavors.forEach { (flavor, abi) -> create(flavor) { dimension = "abi"; ndk { abiFilters.add(abi) } } }
    }

    packaging { jniLibs.useLegacyPackaging = true }

    sourceSets {
        getByName("main") { jniLibs.srcDir(layout.buildDirectory.dir("generated/nodeLib").get().asFile) }
        abiFlavors.keys.forEach { flavor -> maybeCreate(flavor).assets.srcDir(layout.buildDirectory.dir("generated/payload/$flavor/assets").get().asFile) }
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
        val generatedRoot = generatedPayloadDir.get().asFile
        generatedRoot.deleteRecursively()
        generatedRoot.mkdirs()
        if (!payloadDir.exists()) return@doLast
        val aliases = payloadDir.resolve("aliases.txt").takeIf { it.isFile }?.readLines()?.filter { it.isNotBlank() }.orEmpty()
        abiFlavors.forEach { (flavor, abi) ->
            val assetsDir = File(generatedRoot, "$flavor/assets")
            val payloadOut = File(assetsDir, "payload")
            payloadOut.mkdirs()
            val commonSrc = File(payloadDir, "common")
            if (commonSrc.exists()) commonSrc.copyRecursively(File(payloadOut, "common"), overwrite = true)
            val serverSrc = rootProject.projectDir.resolve("../server_bundle")
            if (serverSrc.exists()) serverSrc.copyRecursively(File(payloadOut, "server"), overwrite = true)
            val pkgJson = rootProject.projectDir.resolve("../../package.json")
            if (pkgJson.exists()) pkgJson.copyTo(File(payloadOut, "package.json"), overwrite = true)
            val libSrc = File(payloadDir, "$abi/lib")
            if (libSrc.exists()) {
                val libOut = File(payloadOut, "$abi/lib")
                libOut.mkdirs()
                libSrc.listFiles()?.filter { it.isFile }?.forEach { f -> f.copyTo(File(libOut, f.name), overwrite = true) }
                val all = libOut.listFiles()?.filter { it.isFile } ?: emptyList()
                fun ensure(to: String, from: File) { val dst = File(libOut, to); if (!dst.exists()) from.copyTo(dst, overwrite = true) }
                all.forEach { f ->
                    val n = f.name
                    val soIdx = n.indexOf(".so.")
                    if (soIdx > 0) {
                        val base = n.substring(0, soIdx + 3)
                        ensure(base, f)
                        val maj = n.substring(soIdx + 4).substringBefore('.')
                        if (maj.all { it.isDigit() }) ensure("$base.$maj", f)
                    }
                    if (n.startsWith("libsqlite3.") && n.endsWith(".so")) { ensure("libsqlite3.so", f); ensure("libsqlite3.so.0", f) }
                }
            }
            File(payloadOut, "aliases.txt").writeText(aliases.filter { it.startsWith("$abi/") }.joinToString("\n"))
            val files = payloadOut.walkTopDown().filter { it.isFile && it.name != "manifest.txt" && !it.name.startsWith(".") }.map { "payload/" + it.relativeTo(payloadOut).path.replace('\\', '/') }.sorted().toList()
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
        for (abi in abiFlavors.values) {
            val nodeBin = File(payloadDir, "$abi/bin/node")
            if (nodeBin.exists()) { val targetDir = File(destDir, abi); targetDir.mkdirs(); nodeBin.copyTo(File(targetDir, "libnode.so"), overwrite = true) }
        }
    }
}

tasks.named("preBuild") { dependsOn(syncNodeBinary) }

flutter {
    source = "../.."
}
