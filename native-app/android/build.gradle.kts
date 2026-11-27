allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    fun forceCompileSdk(p: Project) {
        val androidExt = p.extensions.findByName("android") ?: return
        runCatching { androidExt.javaClass.getMethod("setCompileSdkVersion", String::class.java).invoke(androidExt, "android-36") }
        runCatching { androidExt.javaClass.getMethod("setCompileSdkVersion", Int::class.javaPrimitiveType!!).invoke(androidExt, 36) }
        runCatching { androidExt.javaClass.getMethod("setCompileSdk", Int::class.javaPrimitiveType!!).invoke(androidExt, 36) }
        runCatching { androidExt.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType!!).invoke(androidExt, 36) }
    }
    pluginManager.withPlugin("com.android.library") { forceCompileSdk(project); afterEvaluate { forceCompileSdk(project) } }
    pluginManager.withPlugin("com.android.application") { forceCompileSdk(project); afterEvaluate { forceCompileSdk(project) } }
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
