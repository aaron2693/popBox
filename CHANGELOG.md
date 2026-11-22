# Changelog de PopBox

## 2026-11-21 · Revisión de stickers y edición de tamaño

- La foto frontal muestra cuántos stickers se detectaron. Cada sugerencia se revisa por separado con su recorte y opciones para confirmarla, corregirla o descartarla.
- Al terminar la revisión, la app muestra cuántos stickers se confirmaron. Si falta alguno, se puede señalar en la foto y agregarlo al catálogo.
- El alta y la edición de figuras comparten el selector de tamaño. Incluye Plus, formatos habituales y la opción de escribir un tamaño personalizado.

## Exportación del inventario

- Se agregó **Cajas → Exportar a Excel**. El archivo tiene una hoja de **Cajas** con nombre, saga, ubicación y cantidad, y una hoja de **Funkos** con caja, saga, número, nombre, tamaño, año, etiquetas y casilla Chase.
- La exportación incluye cajas vacías y figuras sin caja. Conserva los ceros iniciales de los números. La casilla Chase puede aparecer como VERDADERO o FALSO en lectores antiguos.
- Se agregó el campo **Año** al registrar y editar figuras. Los años sin registrar se exportan vacíos.

## Cámara, reconocimiento y catálogo

- El registro guía al usuario para escanear primero el código de barras y después fotografiar el frente. El código se puede leer en ambas orientaciones. Un aviso visual y un sonido indican que ya se puede fotografiar el frente.
- Los datos del código de barras tienen un campo de detalles propio y se puede consultar la ficha del producto en Funko.com.
- La cámara frontal incluye un marco de alineación y conserva fija la vista previa de la foto. El reconocimiento busca el nombre abajo, el número arriba a la derecha y la saga en el encabezado. Si la lectura del número es dudosa, se deja vacío para revisarlo.
- La app diferencia Chase de Glow in the Dark y permite volver a fotografiar el sello de cerca. Los sellos con cantidad de piezas se tratan por separado de Chase.
- Se agregó un catálogo de stickers con referencias visuales y la opción de guardar muestras propias. La detección combina texto y comparación visual.
- Se guarda un recorte editable del logo de la saga. **Buscar por logo** reúne las figuras de una saga aunque existan varios recortes o variantes del nombre.

## Inventario de Funkos

- Se creó la app para iPhone con SwiftUI y SwiftData. Las cajas pueden tener figuras de una sola saga o de varias. También se pueden conservar figuras sin caja.
- El flujo para armar una caja permite registrar varias figuras seguidas en la misma caja. Cada registro permite revisar la foto, la saga, el número, el tamaño y los stickers antes de guardar.
- Desde la ficha se pueden editar los datos de una figura guardada, actualizar la foto, ajustar el recorte del logo, modificar los stickers o moverla a otra caja.
- Se agregó eliminación por deslizamiento y selección de varias cajas. Al eliminar cajas se puede elegir entre eliminar sus figuras o dejarlas sin caja.
- Se incorporaron el icono, los recursos visuales y el estilo de PopBox.
