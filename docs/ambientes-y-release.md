# Ambientes y release de FIXO

## 1. Ambientes

| | Desarrollo (`dev`) | Producción (`prod`) |
|---|---|---|
| Proyecto de Firebase | `fixo-a7763` | `fixo-prod-2026` |
| App de Android | "FIXO Dev" (`com.example.fixo.dev`) | "FIXO" (`com.example.fixo`) |
| Carpeta de Cloudinary | `fixo` | `fixo-prod` |
| Reglas de Firestore | Las de desarrollo (abiertas a cualquier usuario con sesión) | Por rol (`firestore.rules`) |
| En la app | Franja naranja "DEV" en la esquina | Sin franja |

Las dos apps de Android se pueden tener instaladas a la vez. Los datos, los usuarios y las evidencias de un ambiente nunca se mezclan con los del otro.

### Cómo se elige el ambiente

El ambiente se elige con **`--dart-define=FIXO_ENV`**, igual en el teléfono y en la web:

| Valor | Ambiente |
|---|---|
| `--dart-define=FIXO_ENV=prod` | Producción |
| `--dart-define=FIXO_ENV=dev`, o sin `--dart-define` | Desarrollo |

- **Sin `--dart-define` siempre se usa desarrollo**, para que nadie escriba en producción por accidente.
- **Solo `prod` exacto es producción.** Un valor mal escrito (`PROD`, `produccion`) usa desarrollo.

El valor llega a dos lugares:

```
flutter run --dart-define=FIXO_ENV=prod
   │
   ├── Dart: lib/core/config/app_environment.dart
   │     └── AppEnvironment.current = prod
   │           ├── lib/firebase_options.dart       → proyecto fixo-prod-2026
   │           ├── cloudinary_config.dart          → carpeta fixo-prod
   │           └── lib/app/app.dart                → sin la franja "DEV"
   │
   └── Android (Gradle): android/app/build.gradle.kts
         ├── nombre de la app: "FIXO"
         ├── paquete: com.example.fixo
         └── android/app/firebase/prod/google-services.json
```

Flutter le pasa a Gradle los `--dart-define` codificados en base64, en la propiedad `dart-defines`. `build.gradle.kts` los decodifica y lee `FIXO_ENV`, así Android y Dart usan siempre el mismo ambiente.

Para confirmar con qué ambiente se compiló:

- **En el teléfono:** el nombre de la app ("FIXO" o "FIXO Dev") y la franja "DEV".
- **En la consola:** con `-v` (por ejemplo, `flutter build apk -v --dart-define=FIXO_ENV=prod`), Gradle muestra esta línea:

  ```
  FIXO: ambiente prod (com.example.fixo)
  ```

  Sin `-v`, `flutter` la oculta.

### Cómo se ve la diferencia

| | Desarrollo | Producción |
|---|---|---|
| Nombre en el teléfono | **FIXO Dev** | **FIXO** |
| Ícono | Llave y desarmador con la pastilla naranja **"DEV"** | Llave y desarmador |
| Esquina superior derecha | Franja naranja **"DEV"** | Nada |
| Título de la pestaña (web) | FIXO Dev | FIXO |
| Versión (Ajustes → Apps) | `1.0.0-dev` | `1.0.0` |
| Paquete de Android | `com.example.fixo.dev` | `com.example.fixo` |

Como los paquetes son distintos, las dos apps se pueden tener instaladas a la vez en el mismo teléfono.

### Archivos de configuración

| Archivo | Contenido |
|---|---|
| `lib/core/config/app_environment.dart` | Lee `FIXO_ENV` y decide el ambiente |
| `lib/firebase_options_dev.dart` / `lib/firebase_options_prod.dart` | Opciones de Firebase de cada proyecto |
| `lib/firebase_options.dart` | Elige el de desarrollo o el de producción según el ambiente |
| `android/app/build.gradle.kts` | Lee `FIXO_ENV` para el nombre, el paquete y el `google-services.json` |
| `android/app/firebase/dev/google-services.json` / `android/app/firebase/prod/google-services.json` | Configuración de Firebase de Android para cada ambiente. Gradle copia la que toca a `android/app/google-services.json`, que se genera en cada compilación y no se sube a Git |
| `android/app/icons/dev/res` / `android/app/icons/prod/res` | Ícono de la app de cada ambiente. Gradle agrega solo la carpeta del ambiente que se compila. Se generan con `py tool/generar_iconos.py` (Python 3 + Pillow) a partir de `assets/images/logo_fixo.png`, junto con el ícono de las notificaciones y los de la web |
| `.run/` (Android Studio) y `.vscode/launch.json` (VS Code) | Configuraciones listas para ejecutar "FIXO Dev" y "FIXO Prod" |
| `.firebaserc` | Alias `dev` y `prod` para la CLI de Firebase |

Las `apiKey` de Firebase y el *upload preset* sin firma de Cloudinary son identificadores públicos: van dentro de cualquier app y no dan acceso por sí mismos. Lo que protege los datos son las reglas de Firestore.

## 2. Comandos

### Ejecutar

```bash
# Desarrollo (teléfono o emulador)
flutter run
flutter run --dart-define=FIXO_ENV=dev           # lo mismo, explícito

# Producción (teléfono o emulador)
flutter run --dart-define=FIXO_ENV=prod
flutter run --release --dart-define=FIXO_ENV=prod   # como la versión final

# Web
flutter run -d chrome                            # desarrollo
flutter run -d chrome --dart-define=FIXO_ENV=prod   # producción
```

### Desde el editor

- **Android Studio:** en la lista junto al botón ▶ aparecen **FIXO Dev** y **FIXO Prod** (vienen de la carpeta `.run/`). Se elige una y se presiona ▶.
- **VS Code:** en **Ejecutar y depurar** aparecen **FIXO Dev** y **FIXO Prod** (vienen de `.vscode/launch.json`).

Para hacerlo a mano en Android Studio: **Edit Configurations… → Additional run args → `--dart-define=FIXO_ENV=prod`**.

### Release

```bash
# Android (APK y App Bundle para Play Store)
flutter build apk       --release --dart-define=FIXO_ENV=prod --obfuscate --split-debug-info=build/symbols/prod
flutter build appbundle --release --dart-define=FIXO_ENV=prod --obfuscate --split-debug-info=build/symbols/prod

# Web
flutter build web --release --dart-define=FIXO_ENV=prod
```

- `--obfuscate` cambia los nombres de clases y funciones de Dart en el binario.
- `--split-debug-info` guarda los símbolos aparte, en `build/symbols/prod`. Hay que conservarlos para leer los errores de esa versión, y nunca se publican.
- En Android, R8 reduce y ofusca el código nativo (`isMinifyEnabled`) y quita los recursos que no se usan (`isShrinkResources`).
- **No olvides `--dart-define=FIXO_ENV=prod`.** Sin él, el release sale de desarrollo ("FIXO Dev"). Para confirmarlo, revisa que el APK instalado se llame "FIXO" y no tenga la franja "DEV".
- **El APK para entregar siempre sale de `flutter build` con todas las opciones de arriba.** `flutter run --release` también deja un `app-release.apk` en la misma carpeta, pero sin ofuscar. Si lo corriste después, vuelve a ejecutar `flutter build apk` antes de entregar.
- **Compila el release desde una carpeta sin tu nombre de usuario** (por ejemplo, `C:\fixo-release`). Flutter guarda dentro del binario la ruta del proyecto, y con ella el nombre de tu usuario de Windows.

Salidas (tienen el mismo nombre en los dos ambientes):

| Plataforma | Archivo |
|---|---|
| APK | `build/app/outputs/flutter-apk/app-release.apk` |
| App Bundle | `build/app/outputs/bundle/release/app-release.aab` |
| Web | `build/web/` |

## 3. Firma del release

El release de Android se firma con la llave de `android/key.properties`:

```properties
storePassword=...
keyPassword=...
keyAlias=fixo
storeFile=C:/ruta/al/fixo-release.jks
```

- `key.properties` y los `.jks` están en `android/.gitignore`: **nunca se suben a Git**.
- Hay que respaldar el keystore y su contraseña en un lugar seguro. Sin ellos no se pueden publicar actualizaciones de la app.
- Sin `key.properties` (por ejemplo, en la máquina de alguien que no publica), el release se firma con la llave de debug y Gradle muestra un aviso. Ese APK sirve para probar, pero no para publicar.

## 4. Reglas de Firestore

`firestore.rules` restringe el acceso por rol:

| Colección | Lectura | Escritura |
|---|---|---|
| `usuarios` | Su perfil; técnicos y administradores son visibles; el técnico ve a los residentes | El administrador. Cada quien cambia sus datos de contacto; el técnico, su disponibilidad; la cuenta se reactiva sola al terminar la suspensión |
| `viviendas` | Cualquier usuario con sesión | El administrador |
| `incidencias` | Su vivienda (residente), las asignadas (técnico), todas (administrador) | El residente registra; el técnico asignado atiende; el administrador gestiona |
| `incidencias/{id}/mensajes` | Técnico asignado y residente activo | Mensajes propios mientras la incidencia está activa; no se editan ni se borran |
| `reportesConducta` | Quien reporta y el administrador | Se levantan a nombre propio; el administrador los valida |
| `notificaciones` | Solo los propios | Se crean sin leer; cada quien marca los suyos |
| `contadores` | Cualquier usuario con sesión | Los folios solo avanzan de uno en uno |

### Probarlas

Las pruebas están en `firestore-tests/` y corren contra el emulador de Firestore (necesita Java 11 o más reciente).

```bash
npm --prefix firestore-tests install --include=dev
firebase emulators:exec --only firestore --project demo-fixo "npm --prefix firestore-tests test"
```

`--include=dev` hace falta si la terminal tiene `NODE_ENV=production`, porque así `npm` no instala las dependencias de desarrollo.

### Publicarlas

```bash
firebase deploy --only firestore:rules --project prod
firebase deploy --only firestore:rules --project dev   # cuando el equipo lo decida
```

## 5. Preparar producción

Producción ya está lista para usarse:

| Paso | Estado |
|---|---|
| Proyecto `fixo-prod-2026` (plan Spark) con Firestore en `nam5`, la misma región que desarrollo | Hecho |
| App de Android y app web registradas | Hecho |
| Reglas por rol publicadas | Hecho |
| Authentication con correo electrónico y contraseña | Hecho |
| Primer administrador (cuenta en Authentication y perfil en `usuarios`) | Hecho (01/12/2026) |

A partir de aquí, todo se hace desde la app con el administrador: viviendas, residentes y técnicos.

Opcional: en **Authentication → Configuración → Dominios autorizados**, agregar el dominio donde se publique la versión web.

### Crear otro administrador inicial

Solo hace falta si algún día no queda ningún administrador activo. Mientras exista uno, los demás usuarios se dan de alta desde la app.

1. En **Authentication → Usuarios → Agregar usuario**, crear la cuenta con su correo y contraseña. Copiar su UID.
2. En **Firestore → `usuarios`**, crear un documento con ese UID como ID y estos campos:

   | Campo | Tipo | Valor |
   |---|---|---|
   | `nombre` | string | Nombre del administrador |
   | `correo` | string | El mismo correo, en minúsculas |
   | `telefono` | string | Teléfono a 10 dígitos |
   | `rol` | string | `admin` |
   | `estadoCuenta` | string | `activa` |

La consola de Firebase no pasa por las reglas, así que ahí se puede crear aunque las reglas solo permitan que un administrador cree usuarios.

## 6. Revisión del release

Se revisaron el APK y la web de producción compilados con los comandos de la sección 2:

- **30/11/2026:** revisión completa, incluido el logcat con el APK instalado en un emulador con Android 17.
- **01/12/2026:** al cambiar a `--dart-define`, se volvió a revisar el APK. Se confirmó que se llama "FIXO", que solo trae la configuración de `fixo-prod-2026`, que está ofuscado y firmado con la llave de producción, y que no es de depuración.

| Revisión | Resultado |
|---|---|
| `print`, `debugPrint`, `dart:developer` o logs en `lib/` | Ninguno |
| Errores de Dart y de Flutter en la consola del release | Desactivados con `silenceConsole()` en `main.dart` (PU-778) |
| Mensajes de error al usuario | Siempre propios; nunca el texto de una excepción. Con un inicio de sesión fallido se muestra "Ocurrió un error inesperado. Inténtalo de nuevo." |
| Logcat de la app al iniciar sesión | Sin el correo ni la contraseña escritos y sin mensajes de Dart; solo registros del sistema y del SDK de Firebase |
| Servicio de depuración de Dart (*VM service*) | No se inicia en el release |
| Secretos en el repositorio y en el APK (contraseñas, llaves privadas, `api_secret`) | Ninguno. `key.properties` y el keystore están fuera de Git |
| Configuración de desarrollo dentro del release de producción | No: el ambiente es una constante y el compilador solo deja la de producción |
| Nombres de clases de Dart en el APK | Ofuscados (`--obfuscate`) |
| Rutas de la máquina de quien compila | Flutter guarda la ruta del proyecto; el release se compila desde una carpeta neutral (`C:/fixo-release`) para no exponer el usuario |
| Manifiesto del APK | Sin `debuggable`; `allowBackup="false"`; sin tráfico sin cifrar; firmado con la llave de producción (`CN=FIXO`) |
| *Source maps* en la web | No se generan |
| Archivos de compilación en Git | Se quitó `android/build/reports/problems/problems-report.html`, que se había subido por error; `android/build/` ya está en `.gitignore` |
| Reglas de Firestore | Por rol, publicadas en producción y probadas con 19 casos en el emulador |

### Pendientes conocidos

- **Permisos de almacenamiento:** el plugin `video_compress` pide `WRITE_EXTERNAL_STORAGE` y, con ello, `READ_EXTERNAL_STORAGE`. Solo los usa en Android 9 o anteriores; quitarlos podría romper la compresión de videos en esos teléfonos.
- **`applicationId`:** sigue siendo `com.example.fixo`. Para publicar en Google Play hay que cambiarlo, porque `com.example` no se acepta, y registrar el nuevo paquete en Firebase.
- **Registros del SDK nativo de Firebase:** el SDK escribe algunos registros propios en el logcat, por ejemplo los errores de configuración. No incluyen datos del usuario y no se pueden desactivar desde la app.
