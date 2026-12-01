"""Genera los íconos de FIXO a partir del logo (assets/images/logo_fixo.png).

El ícono es el símbolo del logo (la llave y el desarmador que forman la "X")
sobre fondo blanco. La app de desarrollo lleva además una marca naranja "DEV".

Uso, desde la raíz del proyecto (necesita Python 3 y Pillow):

    py tool/generar_iconos.py

Genera:

* android/app/icons/<dev|prod>/res/...  Íconos de Android de cada ambiente;
  android/app/build.gradle.kts usa los del ambiente que se compila
  (--dart-define=FIXO_ENV).
* android/app/src/main/res/drawable-*/ic_notificacion.png  Ícono pequeño
  de las notificaciones (silueta blanca).
* web/icons/ y web/favicon.png           Íconos de la versión web
  (producción).
"""

from collections import deque
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
LOGO = ROOT / "assets" / "images" / "logo_fixo.png"
ANDROID = ROOT / "android" / "app" / "icons"
WEB = ROOT / "web"

WHITE = (255, 255, 255, 255)
ORANGE = (255, 144, 8, 255)  # AppColors.orange

# Puntos dentro de cada pieza del símbolo en el logo (llave, punta y mango
# del desarmador). Desde ellos se toman los píxeles conectados, así el recorte
# no arrastra la "i" ni la "O" vecinas.
SYMBOL_SEEDS = [(700, 250), (930, 75), (850, 150), (600, 390), (640, 330)]

# Tamaños de Android en píxeles por densidad.
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
LEGACY_DP = 48  # Ícono clásico (Android 7 y anteriores).
ADAPTIVE_DP = 108  # Capas del ícono adaptable (Android 8+).

# Lo que siempre se ve de una capa adaptable es el círculo central de 66 dp
# de 108 (61 %). Las puntas del símbolo están en sus esquinas, así que el
# símbolo cabe en ese círculo si su lado mide como mucho 61 % / √2 ≈ 43 %.
SYMBOL_IN_ADAPTIVE = 0.42
SYMBOL_IN_LEGACY = 0.62


def extract_symbol(logo: Image.Image) -> Image.Image:
    width, height = logo.size
    alpha = logo.getchannel("A").load()
    seen = bytearray(width * height)
    queue = deque(SYMBOL_SEEDS)
    for x, y in SYMBOL_SEEDS:
        seen[y * width + x] = 1
    while queue:
        x, y = queue.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if (
                0 <= nx < width
                and 0 <= ny < height
                and not seen[ny * width + nx]
                and alpha[nx, ny] > 40
            ):
                seen[ny * width + nx] = 1
                queue.append((nx, ny))
    mask = Image.frombytes("L", (width, height), bytes(255 if s else 0 for s in seen))
    symbol = Image.new("RGBA", logo.size, (0, 0, 0, 0))
    symbol.paste(logo, (0, 0), mask)
    return symbol.crop(mask.getbbox())


def fitted(art: Image.Image, box: int) -> Image.Image:
    copy = art.copy()
    copy.thumbnail((box, box), Image.LANCZOS)
    return copy


def font(size: int) -> ImageFont.ImageFont:
    for name in ("arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def dev_badge(canvas: Image.Image, center_y: float, width_ratio: float) -> None:
    """Pastilla naranja "DEV" centrada en [center_y] (fracción del alto)."""
    size = canvas.width
    draw = ImageDraw.Draw(canvas)
    w = int(size * width_ratio)
    h = int(w * 0.42)
    x0 = (size - w) // 2
    y0 = int(size * center_y - h / 2)
    draw.rounded_rectangle((x0, y0, x0 + w, y0 + h), radius=h // 2, fill=ORANGE)
    text_font = font(int(h * 0.62))
    box = draw.textbbox((0, 0), "DEV", font=text_font)
    tw, th = box[2] - box[0], box[3] - box[1]
    draw.text(
        (x0 + (w - tw) / 2 - box[0], y0 + (h - th) / 2 - box[1]),
        "DEV",
        font=text_font,
        fill=WHITE,
    )


def adaptive_foreground(symbol: Image.Image, size: int, dev: bool) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    if not dev:
        art = fitted(symbol, int(size * SYMBOL_IN_ADAPTIVE))
        top = (size - art.height) // 2
    else:
        # Símbolo más chico y arriba, y la pastilla abajo: los dos dentro del
        # círculo que siempre se ve.
        art = fitted(symbol, int(size * 0.33))
        top = int(size * 0.43 - art.height / 2)
    canvas.paste(art, ((size - art.width) // 2, top), art)
    if dev:
        dev_badge(canvas, center_y=0.68, width_ratio=0.28)
    return canvas


def monochrome(symbol: Image.Image, size: int) -> Image.Image:
    """Silueta para los íconos con tema de Android 13+."""
    art = fitted(symbol, int(size * SYMBOL_IN_ADAPTIVE))
    silhouette = Image.new("RGBA", art.size, WHITE)
    silhouette.putalpha(art.getchannel("A"))
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(silhouette, ((size - art.width) // 2, (size - art.height) // 2), silhouette)
    return canvas


def round_icon(symbol: Image.Image, size: int, dev: bool, scale: float) -> Image.Image:
    """Ícono redondo, blanco, con el símbolo (Android 7 y la web)."""
    big = size * 4  # Se dibuja grande y se reduce para suavizar el borde.
    canvas = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(canvas).ellipse((0, 0, big - 1, big - 1), fill=WHITE)
    art = fitted(symbol, int(big * scale * (0.86 if dev else 1)))
    top = (big - art.height) // 2 - (int(big * 0.07) if dev else 0)
    canvas.paste(art, ((big - art.width) // 2, top), art)
    if dev:
        dev_badge(canvas, center_y=0.80, width_ratio=0.40)
    return canvas.resize((size, size), Image.LANCZOS)


def square_icon(symbol: Image.Image, size: int, scale: float) -> Image.Image:
    """Ícono cuadrado, blanco, con el símbolo (web "maskable")."""
    canvas = Image.new("RGBA", (size, size), WHITE)
    art = fitted(symbol, int(size * scale))
    canvas.paste(art, ((size - art.width) // 2, (size - art.height) // 2), art)
    return canvas


ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<!-- Generado por tool/generar_iconos.py -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""

COLORS_XML = """<?xml version="1.0" encoding="utf-8"?>
<!-- Generado por tool/generar_iconos.py -->
<resources>
    <color name="ic_launcher_background">#FFFFFF</color>
</resources>
"""


def write_android(symbol: Image.Image, env: str) -> None:
    dev = env == "dev"
    res = ANDROID / env / "res"
    for density, factor in DENSITIES.items():
        folder = res / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        legacy = round(LEGACY_DP * factor)
        adaptive = round(ADAPTIVE_DP * factor)
        round_icon(symbol, legacy, dev, SYMBOL_IN_LEGACY).save(folder / "ic_launcher.png")
        adaptive_foreground(symbol, adaptive, dev).save(folder / "ic_launcher_foreground.png")
        monochrome(symbol, adaptive).save(folder / "ic_launcher_monochrome.png")
    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(ADAPTIVE_XML, encoding="utf-8")
    values = res / "values"
    values.mkdir(parents=True, exist_ok=True)
    (values / "ic_launcher_background.xml").write_text(COLORS_XML, encoding="utf-8")


def write_web(symbol: Image.Image) -> None:
    icons = WEB / "icons"
    for size in (192, 512):
        round_icon(symbol, size, dev=False, scale=SYMBOL_IN_LEGACY).save(icons / f"Icon-{size}.png")
        # "maskable": el navegador lo recorta; el símbolo queda en la zona segura.
        square_icon(symbol, size, scale=0.6).save(icons / f"Icon-maskable-{size}.png")
    round_icon(symbol, 32, dev=False, scale=0.7).save(WEB / "favicon.png")


NOTIFICATION_DP = 24  # Ícono pequeño de las notificaciones (HU-6.1).


def write_notification_icon(symbol: Image.Image) -> None:
    """Silueta blanca del símbolo: Android pinta así el ícono pequeño de las
    notificaciones. Es igual en los dos ambientes."""
    res = ROOT / "android" / "app" / "src" / "main" / "res"
    for density, factor in DENSITIES.items():
        folder = res / f"drawable-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        size = round(NOTIFICATION_DP * factor)
        art = fitted(symbol, int(size * 0.92))
        silhouette = Image.new("RGBA", art.size, WHITE)
        silhouette.putalpha(art.getchannel("A"))
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        canvas.paste(silhouette, ((size - art.width) // 2, (size - art.height) // 2), silhouette)
        canvas.save(folder / "ic_notificacion.png")


def main() -> None:
    symbol = extract_symbol(Image.open(LOGO).convert("RGBA"))
    for env in ("prod", "dev"):
        write_android(symbol, env)
    write_notification_icon(symbol)
    write_web(symbol)
    print("Íconos generados en android/app/icons/ y web/.")


if __name__ == "__main__":
    main()
