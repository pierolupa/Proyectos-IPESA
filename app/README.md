# IPESA · Tracking Distribución — App (Flutter Web)

App descrita en [`../ARCHITECTURE.md`](../ARCHITECTURE.md), conectada al
backend real (`../backend/`, desplegado en Vercel) que a su vez lee/escribe
la hoja de Google Sheets "IPESA - Guías". No hay datos simulados: todo lo
que hace la app queda guardado de verdad.

Se despliega como **sitio web en Vercel** (no como app nativa de tienda) —
ver la sección "Desplegar en Vercel" más abajo.

## Qué incluye

- **Login simple** (nombre + PIN, ver advertencia de seguridad abajo) como
  pantalla de inicio, con opción de auto-registro ("Crear cuenta" — siempre
  crea la cuenta como Transportista, nunca Administrador). El rol con el
  que se entra lo decide el backend, no un selector previo. Equipo
  Comercial entra sin cuenta, con el link "Rastrear un envío sin cuenta".
- **Transportista**: lista de tareas asignadas (cargadas de la API), flujo
  de "Nueva guía" (foto real con la cámara del dispositivo + GPS real
  obligatorio + lectura de la foto con IA — Gemini, con visión, vía backend
  — que sugiere número de guía, destinatario, destino, pedido y entrega +
  validación de duplicados contra el backend), y flujo de entrega (firma a
  cliente final, comprobante de agencia, o geofencing simulado para
  traslados entre sucursales).
- **Administrador**: panel con todas las guías, filtro por estado, edición
  manual de estado y corrección manual del número de guía.
- **Equipo Comercial**: rastreo público por los últimos 4 dígitos de la
  guía, consultando la API directo (nunca baja la lista completa al
  dispositivo).

## Sesión

Se ingresa con nombre + PIN. El backend devuelve un token que vence a las
12 horas; la app lo manda en cada pedido (`GuiasApi`) y, si vence, vuelve a
entrar sola con la cuenta guardada en el equipo. Si esa cuenta ya no sirve
(PIN cambiado o usuario dado de baja), vuelve a la pantalla de ingreso y lo
explica. Ver "Sesiones y permisos" en `../backend/README.md`.

## Qué falta (ver sección 8 de `ARCHITECTURE.md`)

- Se probó primero un OCR gratis en el navegador (Tesseract.js), pero no
  leía de forma confiable un formulario denso con tablas — se reemplazó
  por IA con visión (Gemini) en el backend, que sí funciona bien y tiene
  un nivel gratis (ver `../backend/README.md`, sección "Leer la guía con
  IA"). Cualquier campo que la IA no lea con confianza queda
  vacío/editable — nunca se confirma nada sin revisión.
- Geofencing real para traslados entre sucursales (hoy es un switch manual).

## Cómo correrlo en desarrollo

```bash
flutter pub get
flutter run -d chrome  # abre la app en el navegador con hot reload
flutter test           # tests de widgets (usan un cliente HTTP simulado)
flutter analyze        # análisis estático
```

El `web/flutter_bootstrap.js` está configurado para cargar CanvasKit desde
los assets locales en vez del CDN de Google, así la app también funciona
detrás de redes corporativas restrictivas.

## Desplegar en Vercel

Es un **proyecto de Vercel separado** del backend (`../backend/`), aunque
viven en el mismo repositorio — Vercel soporta varios proyectos por
repo, cada uno con su propio "Root Directory".

1. En https://vercel.com/new, importa de nuevo el repositorio
   `Proyectos-IPESA` (se puede importar el mismo repo más de una vez, como
   un proyecto nuevo).
2. **Root Directory** → Edit → selecciona **`app`**.
3. **Framework Preset**: "Other".
4. Abre **"Build and Output Settings"** y sobrescribe:
   - **Install Command**: `echo "sin dependencias node"`
   - **Build Command**:
     ```
     git clone https://github.com/flutter/flutter.git -b stable --depth 1 /tmp/flutter && /tmp/flutter/bin/flutter config --enable-web --no-analytics && /tmp/flutter/bin/flutter pub get && /tmp/flutter/bin/flutter build web --release
     ```
   - **Output Directory**: `build/web`
5. No hace falta ninguna variable de entorno (la URL del backend está
   fija en `lib/services/guias_api.dart`).
6. **Deploy**.

La primera build tarda más (~2-3 min, porque descarga Flutter), las
siguientes también (no hay caché de Flutter entre builds) — es normal.

**Caché del navegador:** `vercel.json` hace que los logos y las letras de
`assets/` se guarden un día en el equipo, y después se usan los guardados
mientras se buscan los nuevos. Si cambias uno de esos archivos y debe verse
enseguida, ponle otro nombre. El código de la app, los íconos y CanvasKit no
se guardan así: tienen que ser siempre los de la última publicación.

Cada push a la rama conectada vuelve a desplegar automáticamente, igual
que el backend.
