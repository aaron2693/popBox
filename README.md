# PopBox

PopBox es una app para iPhone que ayuda a catalogar una colección de Funko Pop! y saber en qué caja está guardada cada figura. Puedes organizar cajas por saga, combinar varias sagas en una caja o registrar figuras sin caja.

## Cómo se usa

1. En **Cajas**, crea una caja, indica su ubicación y elige **Armar esta caja**.
2. Escanea el código de barras. Cuando la app confirme la lectura, toma una foto frontal del empaque dentro del marco.
3. Revisa los datos sugeridos, como el nombre, el número y la saga. La app muestra cuántos stickers detectó y te permite confirmar, corregir o descartar cada sugerencia con su recorte. Puedes señalar en la foto algún sticker que falte.
4. Guarda el Funko y escanea el siguiente en la misma caja. Puedes abrir cualquier figura guardada para editar sus datos, cambiar su tamaño, actualizar la foto o moverla a otra caja.

También puedes explorar la colección con **Buscar por logo** y administrar las referencias visuales en el **Catálogo de stickers**. Al eliminar una caja, puedes conservar sus figuras como **Sin caja**.

## Exportar a Excel

Abre **Cajas → Exportar a Excel → Generar y guardar Excel**. El archivo `.xlsx` incluye dos hojas:

| Hoja | Contenido |
| --- | --- |
| **Cajas** | Nombre, saga, ubicación y cantidad de figuras. Incluye las cajas vacías. |
| **Funkos** | Caja, saga, número, nombre, tamaño, año, etiquetas y casilla Chase. Incluye las figuras sin caja. |

Los años sin registrar quedan vacíos. Algunas versiones de Excel y otros lectores muestran la casilla Chase como VERDADERO o FALSO.

## Abrir el proyecto en Xcode

1. Clona este repositorio y abre `PopBox.xcodeproj` en Xcode.
2. Selecciona el esquema **PopBox** y un simulador con iOS 17 o posterior para compilar y explorar la interfaz.
3. Para probar el escaneo y la cámara, selecciona un iPhone compatible, configura tu equipo en **Signing & Capabilities** y concede acceso a la cámara al abrir el escáner.

El proyecto usa **SwiftUI** para la interfaz, **SwiftData** para guardar el inventario en el dispositivo, y **Vision / VisionKit** para el reconocimiento de texto y el escaneo. La detección de stickers combina referencias visuales y texto. Las sugerencias se pueden revisar antes de guardar.

## Documentación

- [Historial de cambios](CHANGELOG.md)
- [Referencias de stickers](STICKER_REFERENCES.md)
