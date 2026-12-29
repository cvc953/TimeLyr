# Changelog

Todos los cambios notables de este proyecto serán documentados en este archivo.

El formato está basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.0.0/),
y este proyecto adhiere a [Semantic Versioning](https://semver.org/lang/es/).

## [Sin publicar]

## [1.2.0] - 2026-12-29

### Añadido

- 🎼 Soporte nativo de lrc.red como fuente principal de TTML sincronizado palabra por palabra, con Lyrics+ (KPoE) como respaldo
- 🔎 Búsqueda manual de TTML con proveedores sincronizados por palabra y vista previa antes de guardar
- 🎨 Temas predefinidos y personalizados, selector de color de acento, acento tomado de la carátula y visor de letras mejorado con indicador de sincronización
- 📚 Biblioteca con índice alfabético A-Z, filtros avanzados por álbum, artista, género y año, botón de actualización y metadatos de género/año
- 🏷️ Etiquetas de estado de letras y opción para ocultarlas, manteniendo indicadores separados para LRC y TTML
- 🗂️ Pantalla «Más» reorganizada por categorías, con copia de seguridad de ajustes y letras (exportar/importar) y reintento de TTML faltantes
- 🔁 Reparación en segundo plano de letras dañadas con progreso en vivo, notificaciones y motivos de fallo por canción
- 🛡️ Lectura del ISRC local para buscar coincidencias exactas en lrc.red y bloquear descargas con un ISRC distinto
- ✍️ Firma persistente opcional para releases de Android y flujos de GitHub Actions para compilar APK y publicar releases

### Cambiado

- ⚡ Las letras TTML se normalizan antes de guardarse y la extracción de texto evita espacios artificiales entre sílabas
- 📥 La notificación de progreso de descarga se mantiene silenciosa y actualizada, y las notificaciones de reparación muestran el avance
- 🎯 Validación de coincidencias de lrc.red más estricta por artista, duración, versión y timing; una TTML que termina antes del audio se acepta, pero una que se pasa se rechaza
- 🧹 Se eliminaron servidores KPoE caídos y las peticiones tienen timeout para no quedar colgadas
- 🔐 La app solicita acceso a todos los archivos en Android antes de reparar o guardar letras
- 📝 Los archivos .lrc se siguen guardando solo desde LRCLib; los resultados con sincronización por palabra de otros proveedores se guardan como .ttml

### Corregido

- 🐛 Las letras dañadas LRC y TTML se detectan y reparan de verdad; si una TTML no tiene timing, se recurre a LRCLib y se elimina la TTML inválida solo si el LRC se guardó
- 🐛 Las búsquedas automáticas y manuales ya no guardan letras de otra canción cuando el ISRC local no coincide; si el ISRC remoto falta, se mantiene el comportamiento anterior
- 🐛 La búsqueda manual de TTML siempre usa el ISRC y la duración locales, incluso si se editan el título o el artista
- 🐛 El diálogo de reparación ya no queda en «buscando» cuando no hay archivos dañados
- 🐛 Las descargas y reparaciones ya no escriben letras cuando falta permiso de escritura y muestran el motivo del fallo

## [1.1.0] - 2026-06-08

### Añadido

- 🛠️ Escaneo y reparación de archivos LRC con timestamps dañados
- 👁️ Vigilancia en segundo plano de la biblioteca y metadatos ampliados de canciones
- 🔄 Respaldo de TTML desde Lyrics+ (KPoE) cuando LRCLib no devuelve letras

### Cambiado

- ⚡ Mejoras de rendimiento en el filtrado de la biblioteca, el escaneo y la navegación
- 🧭 La búsqueda manual separa los servidores TTML de las fuentes LRC

### Corregido

- 🐛 Se evita guardar LRC cuando el TTML no tiene tiempos reales
- 🐛 Se corrigen la conversión de TTML a LRC y la decodificación de entidades XML
