import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// --- Ambiente (desarrollo o producción) ------------------------------------
//
// Se elige con --dart-define=FIXO_ENV=prod (ver docs/ambientes-y-release.md).
// Flutter le pasa a Gradle los --dart-define codificados en base64 en la
// propiedad "dart-defines"; aquí se lee FIXO_ENV para que Android use el
// mismo ambiente que el código de Dart (lib/core/config/app_environment.dart).
// Sin FIXO_ENV, o con un valor desconocido, se usa desarrollo.
val dartDefines: Map<String, String> =
    (project.findProperty("dart-defines") as String?)
        ?.split(",")
        ?.mapNotNull { encoded ->
            runCatching { String(Base64.getDecoder().decode(encoded), Charsets.UTF_8) }.getOrNull()
        }
        ?.mapNotNull { define ->
            define.split("=", limit = 2).takeIf { it.size == 2 }?.let { it[0] to it[1] }
        }
        ?.toMap()
        ?: emptyMap()
// Igual que en Dart: solo el valor exacto "prod" es producción.
val fixoEnv = if (dartDefines["FIXO_ENV"] == "prod") "prod" else "dev"
val isProduction = fixoEnv == "prod"

// Cada ambiente tiene su proyecto de Firebase: se copia su
// google-services.json (android/app/firebase/<ambiente>/) a donde lo busca el
// plugin. La copia se genera en cada compilación y no se sube a Git.
copy {
    from("firebase/$fixoEnv/google-services.json")
    into(projectDir)
}

// Llave de firma de producción. `key.properties` y el keystore nunca se
// suben a Git (ver android/.gitignore); cada quien que publique debe tener
// su copia. Formato en docs/ambientes-y-release.md.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasReleaseKey = keystoreProperties.getProperty("storeFile") != null

android {
    namespace = "com.example.fixo"
    // flutter_local_notifications necesita compilar con el SDK 37 o más.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Lo requiere flutter_local_notifications (HU-6.1).
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        // El nombre de la app cambia por ambiente ("FIXO Dev" / "FIXO").
        resValues = true
    }

    // Ícono de la app: el de producción, o el de desarrollo con la marca
    // "DEV". Se generan con tool/generar_iconos.py.
    sourceSets {
        getByName("main") {
            res.srcDir("icons/$fixoEnv/res")
        }
    }

    defaultConfig {
        // Desarrollo se instala como otra app, junto a la de producción.
        applicationId = if (isProduction) "com.example.fixo" else "com.example.fixo.dev"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = if (isProduction) flutter.versionName else "${flutter.versionName}-dev"
        resValue("string", "app_name", if (isProduction) "FIXO" else "FIXO Dev")
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Sin key.properties (por ejemplo, en la máquina de alguien que no
            // publica) se firma con la llave de debug: sirve para probar, pero
            // no para publicar.
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("FIXO: falta android/key.properties; el release se firma con la llave de debug.")
                signingConfigs.getByName("debug")
            }
            // R8 quita el código que no se usa y ofusca los nombres de clases.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

logger.lifecycle("FIXO: ambiente $fixoEnv (${android.defaultConfig.applicationId})")

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
