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
// Eklentiler (ör. file_picker) eski compileSdk ile derleniyor; AndroidX bağımlılıkları
// 36 istiyor. Eski kalan kütüphane modüllerini 36'ya yükselt (davranış değişmez,
// yalnız derleme API düzeyi). evaluationDependsOn'dan ÖNCE kaydedilmeli.
subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android") ?: return@afterEvaluate
        if (!plugins.hasPlugin("com.android.library")) return@afterEvaluate
        val getter = ext.javaClass.methods.firstOrNull { it.name == "getCompileSdk" && it.parameterTypes.isEmpty() }
        val current = (getter?.invoke(ext) as? Int) ?: 0
        if (current in 1..35) {
            ext.javaClass.methods.firstOrNull { it.name == "setCompileSdk" && it.parameterTypes.size == 1 }?.invoke(ext, 36)
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// OKEYX_ZERO_NOISE_COMPILERS
subprojects {
    tasks.withType<org.gradle.api.tasks.compile.JavaCompile>().configureEach {
        options.compilerArgs.addAll(listOf("-Xlint:none", "-nowarn"))
    }
}