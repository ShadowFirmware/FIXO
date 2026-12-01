# Reglas de R8 para el release (ver build.gradle.kts).
# Flutter y los plugins (Firebase, flutter_local_notifications, etc.) ya
# agregan sus propias reglas; aquí solo van las de la app.

# Quita los mensajes de Log de Android del código de la app en el release.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
