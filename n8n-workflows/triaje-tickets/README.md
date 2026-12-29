# Triaje inteligente de tickets

Automatización en **n8n** que recibe tickets de soporte, detecta duplicados, los clasifica por categoría y urgencia, los asigna a un equipo, redacta una respuesta basada en la documentación y pide aprobación humana por correo.

**Stack:** n8n (Docker) · Neon PostgreSQL + pgvector · OpenAI · Google Drive · Gmail

> Proyecto de portafolio. Los tickets y las políticas de prueba son ficticios.

## Contenido

- [Qué hace](#qué-hace)
- [Flujo](#flujo)
- [Workflows](#workflows)
- [Contrato de datos](#contrato-de-datos)
- [Formatos soportados](#formatos-soportados)
- [Requisitos](#requisitos)
- [Puesta en marcha](#puesta-en-marcha)
- [Cómo se usa](#cómo-se-usa)
- [Parámetros ajustables](#parámetros-ajustables)
- [Modelo de datos](#modelo-de-datos)
- [Decisiones de diseño](#decisiones-de-diseño)
- [Resultados](#resultados)
- [Consideraciones y límites](#consideraciones-y-límites)
- [Solución de problemas](#solución-de-problemas)
- [Mejoras futuras](#mejoras-futuras)

## Qué hace

- **Valida** cada ticket y evita guardar dos veces el mismo `id_externo`.
- **Detecta duplicados** por significado, aunque estén escritos con otras palabras.
- **Clasifica** categoría y urgencia, y asigna el equipo correspondiente.
- **Sugiere una respuesta** a partir de documentos de Google Drive (RAG).
- **Pide aprobación** por correo antes de dar una respuesta por buena.
- **Sincroniza la documentación**, incluidos los archivos modificados o eliminados.
- **Avisa por correo** cuando un workflow falla.

## Flujo

```mermaid
flowchart TD
  A[POST /webhook/tickets] --> B{¿Datos válidos?}
  B -- No --> B1[400]
  B -- Sí --> C[(Guardar ticket)]
  C --> D{¿Se puede procesar?}
  D -- No --> D1[409]
  D -- Sí --> E[Embedding y búsqueda de similares]
  E --> F{¿Duplicado?}
  F -- Sí --> F1[201: vinculado al original]
  F -- No --> G[Clasificar y asignar equipo]
  G --> H[Buscar documentación y redactar]
  H --> I[201: ticket clasificado]
  I --> J[Correo de aprobación]
  J --> K{Decisión}
  K -- Aprobar --> L[respondido]
  K -- Rechazar --> M[en_revision]

  N[Carpeta de Google Drive] -. cada 15 min .-> O[(documentos_soporte)]
  O -.-> H
```

## Workflows

Cada workflow incluye *sticky notes* que explican sus bloques.

### `01-entrada-tickets.json`

| Bloque | Función |
|---|---|
| Entrada y validación | Webhook protegido, limpieza de campos y registro del ticket |
| Duplicados | Embedding y comparación con tickets recientes del mismo cliente |
| Clasificación y asignación | Categoría, urgencia, confianza y equipo |
| Respuesta con documentación | Recupera 3 fragmentos y redacta un borrador |
| Aprobación humana | Correo HTML, pausa hasta la decisión y página de confirmación |

### `02-sincronizar-documentacion.json`

| Bloque | Función |
|---|---|
| Detectar cambios | Lista la carpeta, borra lo eliminado y filtra lo nuevo o modificado |
| Obtener el texto | Exporta Google Docs; convierte PDF y Word mediante una copia temporal |
| Indexar | Divide en fragmentos, genera embeddings y los reemplaza en Neon |

### `03-aviso-errores.json`

Envía un correo con el workflow, el nodo, el mensaje de error y el enlace a la ejecución.

## Contrato de datos

### Petición

`POST http://localhost:5678/webhook/tickets`

| Cabecera | Valor |
|---|---|
| `X-API-Key` | La clave definida en la credencial Header Auth |
| `Content-Type` | `application/json` |

| Campo | Tipo | Obligatorio | Regla |
|---|---|---|---|
| `id_externo` | texto | Sí | Identificador único en el sistema de origen |
| `cliente_email` | texto | Sí | Formato de correo válido; se guarda en minúsculas |
| `asunto` | texto | Sí | Se recorta a 200 caracteres |
| `descripcion` | texto | Sí | Se recorta a 5,000 caracteres |

```json
{
  "id_externo": "T-001",
  "cliente_email": "cliente1@ejemplo.com",
  "asunto": "Cobro doble este mes",
  "descripcion": "Me cobraron dos veces la suscripción de diciembre."
}
```

### Respuestas

**201, ticket clasificado**

```json
{
  "ok": true,
  "id": "1",
  "categoria": "facturacion",
  "urgencia": "alta",
  "confianza": "0.98",
  "estado": "clasificado",
  "equipo": "Finanzas",
  "respuesta_sugerida": "..."
}
```

**201, duplicado**

```json
{ "ok": true, "id": "2", "duplicado_de": "1", "similitud": "0.732" }
```

| Código | Motivo |
|---|---|
| 400 | Falta un campo o el correo no es válido; el detalle viene en `errores` |
| 403 | Clave de API ausente o incorrecta |
| 409 | El ticket ya fue recibido |

### Categorías, urgencias y estados

| Categoría | Equipo |
|---|---|
| `facturacion` | Finanzas |
| `tecnico` | Soporte Técnico |
| `cuenta` | Accesos y Cuentas |
| `ventas` | Ventas |
| `otro` | Atención General |

| Urgencia | Criterio |
|---|---|
| `critica` | Servicio detenido o riesgo de seguridad |
| `alta` | Afecta dinero o tiene fecha límite cercana |
| `media` | Una función falla o el usuario está bloqueado |
| `baja` | Dudas, solicitudes o sugerencias |

| Estado | Significado |
|---|---|
| `nuevo` | Guardado, sin clasificar |
| `duplicado` | Vinculado a un ticket anterior |
| `clasificado` | Clasificado, pendiente de decisión |
| `en_revision` | Confianza baja, sin respaldo documental o rechazado |
| `respondido` | Respuesta aprobada (todavía no se envía al cliente) |

## Formatos soportados

| Formato | Soportado | Cómo se procesa |
|---|---|---|
| Google Docs | Sí | Exportación a texto |
| PDF | Sí | Copia temporal como Google Docs |
| Word (`.docx`) | Sí | Copia temporal como Google Docs |
| Word antiguo (`.doc`), hojas, presentaciones, imágenes | No | Se ignoran |

## Requisitos

- Docker Desktop
- n8n 3.x (se levanta con Docker)
- Proyecto en [Neon](https://neon.tech)
- API key de OpenAI con saldo (`text-embedding-3-small` y `gpt-5.4-mini`)
- Proyecto de Google Cloud con **Drive API** y **Gmail API**, y credenciales OAuth
- Postman o `curl` para enviar tickets

## Puesta en marcha

### 1. Base de datos

En el **SQL Editor** de Neon, ejecuta el contenido de [`archivos/tablas.sql`](archivos/tablas.sql).

### 2. n8n

Crea una carpeta local con este `docker-compose.yml`:

```yaml
services:
  n8n:
    image: docker.n8n.io/n8nio/n8n:${N8N_VERSION:-latest}
    restart: unless-stopped
    ports:
      - "127.0.0.1:5678:5678"
    environment:
      N8N_ENCRYPTION_KEY: ${N8N_ENCRYPTION_KEY}
      GENERIC_TIMEZONE: America/Monterrey
      TZ: America/Monterrey
    volumes:
      - n8n_data:/home/node/.n8n

volumes:
  n8n_data:
```

Junto a él, crea un archivo `.env`:

```
N8N_ENCRYPTION_KEY=una-cadena-larga-y-aleatoria
N8N_VERSION=latest
```

Ejecuta `docker compose up -d` y abre `http://localhost:5678`.

### 3. Credenciales

| Credencial | Uso |
|---|---|
| Postgres | Datos de conexión de Neon, con SSL en `require` |
| OpenAI | Embeddings, clasificación y redacción |
| Google Drive OAuth2 | Lectura y conversión de documentos |
| Gmail OAuth2 | Aprobaciones y avisos de error |
| Header Auth | Nombre `X-API-Key` y una clave propia |

### 4. Importar los workflows

Importa cada JSON en un workflow nuevo, en este orden, y asigna las credenciales en cada nodo que las pida.

1. **`03-aviso-errores.json`:** cambia `tu-correo@gmail.com` y publícalo.
2. **`02-sincronizar-documentacion.json`:** en **Listar carpeta**, parámetro `q`, cambia `ID_DE_TU_CARPETA`.
3. **`01-entrada-tickets.json`:** en **Enviar correo**, cambia `tu-correo@gmail.com`.

En los workflows 01 y 02, selecciona el de errores en **Settings → Error workflow**.

### 5. Cargar la documentación

1. Descomprime `archivos/documentos_prueba_base_conocimiento.zip`. Contiene 10 documentos ficticios: un Word y un PDF por cada categoría.
2. Súbe 1 por cada categoría a una carpeta de Google Drive. El ID de la carpeta es el texto que aparece en la URL después de `/folders/`.
3. Ejecuta a mano el workflow 02 y comprueba el resultado en Neon:

```sql
SELECT metadata->>'titulo' AS archivo, count(*) AS fragmentos
FROM public.documentos_soporte
GROUP BY 1
ORDER BY 1;
```

4. Publica los workflows 02 y 01.

## Cómo se usa

1. Envía un ticket:

```bash
curl -X POST http://localhost:5678/webhook/tickets \
  -H "X-API-Key: TU_CLAVE" \
  -H "Content-Type: application/json" \
  -d '{"id_externo":"T-001","cliente_email":"cliente1@ejemplo.com","asunto":"Cobro doble","descripcion":"Me cobraron dos veces este mes."}'
```

2. Revisa el correo de aprobación en la misma computadora donde corre n8n.
3. Pulsa **Aprobar respuesta** o **Rechazar**.
4. Consulta el resultado:

```sql
SELECT id, id_externo, categoria, urgencia, estado, duplicado_de, similitud
FROM soporte.tickets
ORDER BY id DESC;
```

Para actualizar la base de conocimiento, edita los archivos de la carpeta. Los cambios se aplican en la siguiente sincronización o al ejecutar el workflow 02 a mano.

## Parámetros ajustables

| Parámetro | Valor | Dónde se cambia |
|---|---|---|
| Umbral de duplicado | `0.62` | **Buscar duplicado**, Query Parameters |
| Ventana de duplicados | 7 días | **Buscar duplicado**, SQL |
| Confianza mínima | `0.7` | **Asignar equipo**, SQL |
| Fragmentos recuperados | 3 | **Buscar documentación**, `LIMIT` |
| Tamaño de fragmento | 1,200 caracteres | **Trocear** (`MAX` y la expresión de corte) |
| Frecuencia de sincronización | 15 minutos | **Cada 15 minutos** |
| Modelo de lenguaje | `gpt-5.4-mini` | Los dos nodos **OpenAI Chat Model** |
| Espera para reprocesar un ticket incompleto | 2 minutos | **Guardar ticket**, SQL |
| Equipos | 5 | Tabla `soporte.equipos` |

Cambiar el modelo de embeddings obliga a revisar la dimensión de los vectores (1536), volver a indexar los documentos y recalibrar el umbral. Para agregar categorías hay que actualizar la tabla, el esquema JSON y el mensaje de **Clasificar**.

## Modelo de datos

| Tabla | Contenido |
|---|---|
| `soporte.equipos` | Relación entre categoría y equipo |
| `soporte.tickets` | Ticket, clasificación, borrador, duplicado, estado y embedding |
| `public.documentos_soporte` | Fragmentos, metadatos del archivo y embeddings |

## Decisiones de diseño

- **Idempotencia:** `id_externo` es único, así que los reenvíos no crean tickets repetidos.
- **Duplicados por cliente:** dos clientes con el mismo problema son dos casos distintos.
- **Salida estructurada:** el modelo solo puede elegir categorías y urgencias definidas.
- **Humano en el circuito:** una persona decide sobre cada respuesta sugerida.
- **Sincronización programada:** permite detectar archivos eliminados.
- **Seguridad:** el webhook exige clave, el contenido del cliente se escapa en el correo y el modelo recibe la indicación de no seguir instrucciones del ticket.

## Consideraciones y límites

**Funcionales**

- La respuesta aprobada no se envía al cliente.
- Un ticket se puede reenviar solo si quedó sin clasificar y sin marcar como duplicado. Si falla después, hay que corregirlo a mano.
- Una política eliminada puede usarse hasta la siguiente sincronización. Los borradores ya creados no cambian.
- La sincronización no recorre subcarpetas y lista un máximo de 1,000 archivos.
- La calidad del texto extraído de un PDF depende del documento, sobre todo si es escaneado.

**Seguridad y privacidad**

- El contenido de los tickets y documentos se envía a OpenAI. No uses datos reales sin revisar tus obligaciones de privacidad.
- Los enlaces de aprobación usan `GET`. En un entorno público, un filtro de correo podría abrirlos solo; conviene pedir confirmación con `POST`.
- Está pensado para ejecutarse en local. Para publicarlo hacen falta HTTPS y una URL pública configurada en n8n.
- No subir `.env`, claves, correos personales ni IDs de carpetas.

**Operación y costos**

- OpenAI cobra por uso; conviene definir un límite de gasto.
- La sincronización consulta Neon cada 15 minutos, lo que consume horas de cómputo del plan.
- Si la conversión de un archivo falla, puede quedar una copia `tmp-conversion` en la raíz de Drive.
- Una aplicación OAuth externa en modo *Testing* requiere volver a autorizar cada 7 días.

## Solución de problemas

| Síntoma | Qué revisar |
|---|---|
| El webhook responde 404 | Que el workflow esté publicado y uses `/webhook/` |
| Responde 409 en una prueba nueva | Cambia `id_externo` |
| No llega el correo | Credencial de Gmail, destinatario y carpeta de spam |
| El enlace de aprobación no abre | Que n8n esté activo y abras el correo en esa computadora |
| No se indexan documentos | ID de la carpeta, formato y permisos de Drive |
| No llegan avisos de error | Que el workflow de errores esté asignado; no se activa en pruebas manuales |

## Mejoras futuras

- Enviar al cliente la respuesta aprobada.
- Permitir editar el borrador antes de aprobarlo.
- Detectar incidentes que afectan a varios clientes.
- Evaluar con tickets ambiguos o con varios problemas.
- Añadir un panel con métricas por categoría, urgencia y tiempo de respuesta.

## Estructura del repositorio

```
.
├── 01-entrada-tickets.json
├── 02-sincronizar-documentacion.json
├── 03-aviso-errores.json
├── archivos/
│   ├── tablas.sql
│   └── documentos_prueba_base_conocimiento.zip
└── README.md
```
