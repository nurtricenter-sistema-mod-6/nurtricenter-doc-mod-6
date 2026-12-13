# Reglas mínimas del sistema integrado — Nur-tricenter

Reglas comunes que los seis microservicios y el gateway cumplen. Las reglas internas de cada servicio (su
`CLAUDE.md` y `.claude/rules/`) las acotan, nunca las contradicen.

**DEBE** = obligatoria. **DEBERÍA** = recomendada; si no se cumple, el motivo se justifica.

## 0. Gobierno

| Id | Regla |
|---|---|
| G1 | **DEBE** existir una sola fuente de verdad para lo transversal: este documento y el catálogo de eventos (`ESTADO-IMPLEMENTACION.md` §5). Los documentos de cada servicio (`docs/DESIGN.md`, `CLAUDE.md`, README) describen su interior y no pueden contradecirla. |
| G2 | **DEBE** cambiarse un contrato de integración en este orden: catálogo, productor, consumidores. Ningún productor cambia un payload con consumidores sin actualizarlos. |
| G3 | **DEBE** mantenerse el código como la verdad cuando un documento lo contradice: se corrige uno de los dos, nunca quedan distintos. |

## 1. Arquitectura (Clean / Hexagonal)

| Id | Regla | Verificación |
|---|---|---|
| A1 | **DEBEN** apuntar hacia adentro las dependencias: Presentación → Application → Domain, con Infrastructure implementando los puertos. Domain no importa ORM, web, broker ni serialización. | `.csproj` / `import` de Domain. |
| A2 | **DEBE** quedar Application libre de ORM (EF Core, SQLAlchemy). Una query que necesita el ORM vive en Infrastructure detrás de una interfaz, o con el record de la query en Application y su handler en Infrastructure. | `grep Microsoft.EntityFrameworkCore` en `*.Application`. |
| A3 | **DEBEN** estar separados los eventos de dominio y los de integración. La traducción ocurre en el borde (Application o Infrastructure), nunca en el agregado. | Los eventos de dominio no se serializan al broker. |
| A4 | **NO DEBE** haber HTTP síncrono entre servicios en tiempo de ejecución. Una excepción se documenta con su motivo. Los clientes HTTP que solo usan los tests Pact están permitidos y se declaran como tales. | Registro en DI de los clientes HTTP. |
| A5 | **DEBE** seguir toda respuesta HTTP el mismo formato. Todo éxito responde **200** con cuerpo JSON (nunca 201 ni 204). Una creación o un comando devuelven el recurso como lo devuelve su GET; si el recurso se borra físicamente, se devuelve `{ "<entidad>Id": … }`. Los nombres JSON en HTTP son **camelCase** (los eventos siguen M7). Toda respuesta es JSON, incluidos los errores y `/health`. Excepciones, porque sirven contenido y no datos: el archivo de una evidencia (`GET /evidencias/{id}`) y el mapa HTML de la demo (`GET /api/rutas/{id}/mapa`); sus errores sí son JSON. | Test de cuerpo por creación y comando. |

## 2. DDD

| Id | Regla | Verificación |
|---|---|---|
| D1 | **DEBEN** comprobarse las invariantes dentro del agregado, antes de mutar estado, citando su código (`// I4 (RN-16)`). Un handler no decide reglas que pertenecen al agregado. | Un test unitario de dominio por invariante. |
| D2 | **DEBE** responder 400 o 409 todo fallo de negocio esperable, nunca 500. Detalle abajo. | Entradas inválidas desde el endpoint. |
| D3 | **DEBE** modificarse **un agregado por transacción**. Lo que afecta a otro agregado u otro BC viaja por evento. | Command handlers. |
| D4 | **DEBE** aplicarse cada regla del caso de estudio en su BC dueño (§2.1), y solo ahí. | Tabla §2.1. |
| D5 | **DEBE** emitir un evento de dominio todo cambio de estado que otro BC necesita conocer, incluido el día de reposición de catering. | Catálogo de eventos. |
| D6 | **NO DEBE** completarse un dato faltante con un valor inventado (`Guid.Empty`, coordenadas por defecto, dirección «Por definir» sin estado explícito): es un estado del modelo (pendiente) o un error. **Excepción vigente:** producción usa coordenadas por defecto, y en `paquetes.listos` publica la zona `"Sin zona"` cuando la entrega no la trae y la ciudad fija `"Santa Cruz de la Sierra"`, hasta que catering geolocalice (`DESIGN.md` §19 y §21 de producción). | `grep Guid.Empty`, coordenadas literales. |
| D7 | **DEBE** calcularse el «hoy» del negocio en `America/La_Paz` con un reloj inyectable (`TimeProvider` en .NET, un puerto de reloj en Python), nunca con `DateTime.Now`, `DateTime.UtcNow`, `date.today()` ni `datetime.now()` en Domain o Application. `DateTime.UtcNow` solo se admite en metadatos de infraestructura (`ocurrido_en` del outbox, `recibido_en` del inbox). | `chequeos-reglas.ps1` de cada repo. |
| D8 | **DEBE** guardar `fecha_creacion` y `fecha_modificacion` todo lo que se crea o se modifica. Se almacenan como instante (`timestamptz` o `datetimeoffset`), las fija la capa de persistencia (nunca el handler) y se devuelven en **UTC-4** con `-04:00`. | Test de integración de persistencia. |

### D2 en detalle

- **Entrada externa: nunca `Parse`, siempre `TryParse`** con la petición (cuerpo, ruta y query), el payload de un evento y la configuración. Dos excepciones: la configuración que se lee al arrancar puede fallar rápido y detener el servicio (por ejemplo el secreto JWT), porque es un error de despliegue; y las conversiones de EF (`HasConversion`) de valores que escribió el propio servicio pueden usar `Parse`, porque un valor desconocido en la base es corrupción y debe fallar fuerte.
- En .NET se lanza `DomainException(Error)`; en Python, una excepción de dominio que traduce un handler común.
- El mismo caso responde igual en todos los servicios:
  - Id o valor mal formado o vacío: 400 `ID_INVALIDO`, nunca 404 (sin restricciones `:guid` en las rutas .NET).
  - Id bien formado que no existe, en la ruta o en el cuerpo: **400** `<ENTIDAD>_NO_ENCONTRADO`. Si la entidad es la réplica de otro BC que todavía puede no haber llegado por evento, responde el código de la invariante (por ejemplo `C1_PACIENTE_DESCONOCIDO`).
  - **404 solo para un path que no existe**, fuera de los prefijos del gateway. Dentro de un prefijo, un path o método que la matriz de roles del gateway no declara cae en la ruta comodín solo-admin: 403 `ACCESO_DENEGADO` a quien no es admin.
  - Denegación por rol o pertenencia: 403 `ACCESO_DENEGADO`.
- Cada error de negocio tiene **un código único** (un código, un caso, un mensaje) y un mensaje en español con tilde. No se usa 422.

### 2.1 Dueño de cada regla del caso de estudio

| Regla del caso | BC dueño | Cómo la conocen los demás |
|---|---|---|
| Duración del plan: 15 o 30 días (`DuracionPlan`); el contrato de catering dura 15 o 30. El plan de asesoramiento de 15 días no se valida: el plan no conoce el servicio contratado y el contrato de ASESORAMIENTO dura un día | ms-plan-nutricional (plan) y ms-contratos (contrato de catering) | `servicio.contratado` / `plan_nutricional.creado` |
| Facturación al contratar | ms-contratos | `factura.emitida` |
| Controles facturados aparte solo sin catering activo | ms-contratos | `evaluacion.registrada` (`tipo = "CONTROL"`; la consulta inicial no la emite) |
| Ciclo de vida del calendario: lo gobierna **el contrato**, no el plan (un plan cancelado no cancela un catering contratado) | ms-catering, que reacciona a `contrato.*` | `calendario.*` |
| Dirección por día, días sin entrega y anticipación de 2 días, que también rige la cancelación del calendario (hoy y mañana se entregan igual) | ms-catering | `direccion_entrega.cambiada`, `dia_sin_entrega.marcado`, `calendario.cancelado` (solo fechas desde hoy + 2) |
| Producción el día anterior con las entregas confirmadas | ms-produccion, a partir del corte D-1 de catering | `entregas_del_dia.confirmadas` → `paquetes.listos` |
| Etiqueta del paquete con datos del paciente, dirección e identificación | ms-produccion | `paquetes.listos` |
| Rutas con geolocalización y constancia de entrega | ms-logistica | `ruta.optimizada`, `entrega.confirmada`, `incidencia_entrega.registrada` |
| Evolución de mediciones visible para el paciente | ms-pacientes-evaluacion | endpoint propio (rol `paciente`, S4) |

### 2.2 Catálogo genérico de errores (D2.1)

Todo error responde `{ "codigo": "...", "mensaje": "..." }`. Los casos que no son de negocio usan exactamente
estos códigos y mensajes en los seis servicios y en el gateway. `{campo}` es el nombre del campo o parámetro
en camelCase. El detalle técnico va al log, nunca a la respuesta.

| Caso | HTTP | `codigo` | `mensaje` |
|---|---|---|---|
| Fallo inesperado (bug real) | 500 | `ERROR_INTERNO` | Ocurrió un error interno. Intente nuevamente o contacte al administrador. |
| Base de datos o broker inalcanzable | 503 | `SERVICIO_NO_DISPONIBLE` | El servicio no está disponible en este momento. Intente nuevamente en unos segundos. |
| Restricción única o clave foránea violada (sin índice con nombre de negocio) | 409 | `CONFLICTO_DE_DATOS` | La operación entra en conflicto con datos existentes. |
| Concurrencia optimista | 409 | `CONFLICTO_DE_CONCURRENCIA` | El recurso fue modificado por otra operación. Consúltelo de nuevo e intente otra vez. |
| Cuerpo ilegible, campo con un tipo incorrecto o enum desconocido que no se puede leer al deserializar (binding) | 400 | `SOLICITUD_INVALIDA` | El campo '{campo}' no tiene un valor válido. — o, sin campo: La solicitud no es válida. |
| Valor ya leído que rechaza un value object o el dominio (`ArgumentException`, `ValueError`), incluido un enum que se convierte dentro del dominio | 400 | `VALOR_INVALIDO` | Un valor de la solicitud no es válido. |
| Id mal formado (ruta o query) o vacío (`Guid.Empty`) | 400 | `ID_INVALIDO` | El identificador '{campo}' no tiene un formato válido. |
| Longitud o rango excedido en la base | 400 | `DATO_FUERA_DE_RANGO` | Un valor de la solicitud excede la longitud o el rango permitido. |
| Cuerpo demasiado grande | 413 | `SOLICITUD_DEMASIADO_GRANDE` | La solicitud supera el tamaño máximo permitido. |
| Content-Type no soportado | 415 | `TIPO_DE_CONTENIDO_NO_SOPORTADO` | El tipo de contenido de la solicitud no está soportado. |
| Path inexistente | 404 | `RECURSO_NO_ENCONTRADO` | El recurso solicitado no existe. |
| Método no permitido | 405 | `METODO_NO_PERMITIDO` | El método HTTP no está permitido en este recurso. |
| Sin token o token inválido | 401 | `NO_AUTENTICADO` | Se requiere un token válido emitido por el API Gateway. |
| Rol insuficiente o recurso ajeno | 403 | `ACCESO_DENEGADO` | No tiene permiso para realizar esta operación. |
| Límite de solicitudes (gateway) | 429 | `DEMASIADAS_SOLICITUDES` | Se superó el límite de solicitudes. Intente nuevamente en un minuto. |

Un error de negocio (400 o 409) usa el código propio de su catálogo (`DESIGN.md` de cada servicio), nunca uno
de esta tabla.

## 3. Mensajería (RabbitMQ)

| Id | Regla | Verificación |
|---|---|---|
| M1 | **DEBE** usarse un único exchange topic durable, `nurtricenter.events`. Routing keys `<entidad>.<participio>` en snake_case (`contrato.cancelado`), y una cola durable `<servicio>.eventos` por servicio. | Definiciones del broker. |
| M2 | **DEBE** tener dead letters todo consumidor: `nurtricenter.events.dlx` con una cola `<cola>.dlq`. Un mensaje inválido o agotado va a la DLQ, nunca se descarta. | `rabbitmqctl list_queues` muestra 6 `.dlq`. |
| M3 | **DEBE** reintentarse una vez un fallo transitorio (incluida una carrera de concurrencia, `DbUpdateConcurrencyException`), y después va a la DLQ. Un mensaje que viola el contrato va directo a la DLQ, igual que uno que rechaza una regla de negocio (`DomainException` o el error de dominio de Python): es determinista y reintentarlo falla igual. | Test del consumidor. |
| M4 | **DEBE** escribirse el **Outbox** en la misma transacción que el agregado. Un relay en segundo plano publica con *publisher confirms*, y `message_id` es el Id de la fila de outbox. El relay toma las filas con un bloqueo de fila que salta las bloqueadas (`FOR UPDATE SKIP LOCKED` en PostgreSQL, `UPDLOCK, READPAST` en SQL Server), así que cada fila la publica una sola réplica, y aparta una fila (`fallido_en`) tras **10 intentos** fallidos con el broker disponible; una caída del broker no cuenta intentos. | Integración: rollback ⇒ sin fila; relay: tope de intentos, broker caído y (en .NET) dos relays concurrentes. |
| M5 | **DEBE** registrarse el **Inbox** (`message_id` + consumidor) en la misma transacción que el efecto del manejador. | Un solo commit por mensaje. |
| M6 | **DEBEN** ser idempotentes los manejadores de todas formas, como defensa ante una redelivery. | El mismo mensaje dos veces da el mismo estado. |
| M7 | **DEBEN** seguir los payloads el formato común: Ids UUID en texto, fechas de negocio `YYYY-MM-DD`, importes decimales como texto. Los instantes de auditoría viajan como timestamp ISO 8601: `fechaRegistro` de `paciente.registrado`, `fechaConfirmacion` de `contrato.confirmado`, `fechaAnulacion` de `contrato.anulado` y `fechaCancelacion` de `orden.cancelada`; ningún consumidor actúa sobre ellos. Excepciones: las coordenadas viajan como número JSON, y `monto` de `factura.emitida` también (evento informativo sin consumidores). Cada evento conserva el estilo de nombres de su productor (.NET camelCase, Python snake_case) y los consumidores toleran los dos. | Tests de contrato (Pact). |
| M8 | **DEBE** tener todo evento publicado al menos un consumidor con efecto, o estar marcado como **informativo** en el catálogo con su motivo. | Catálogo §5. |

## 4. Seguridad

| Id | Regla | Verificación |
|---|---|---|
| S1 | **DEBE** ser el gateway la única entrada pública. Los puertos de los servicios se publican solo en el compose de desarrollo, y la demo se hace por `:5000`. | Demo por el gateway. |
| S2 | **DEBE** validar el JWT cada servicio por su cuenta, con la autenticación **activada por defecto**. Apagarla requiere una variable explícita de desarrollo. | Llamada directa sin token ⇒ 401. |
| S3 | **DEBE** declarar roles explícitos cada endpoint. Un `[Authorize]` sin roles, o su equivalente en Python, solo se permite en lecturas listadas como «cualquier usuario autenticado». | `grep "\[Authorize\]"` sin `Roles`. |
| S4 | **DEBE** comprobarse la **pertenencia**: con rol `paciente`, el servicio verifica que el recurso sea del paciente del claim `paciente_id` (lo emite el gateway; sin él, 403). `sub` es el nombre de usuario, no el PacienteId. Se aplica a calendario, evaluaciones y contratos propios. Con rol `repartidor`, logística verifica que la ruta sea del repartidor del claim `repartidor_id` (lo emite el gateway después de que el admin vincula el usuario con su repartidor; sin él, 403); el admin no se filtra. | Paciente A modifica el recurso de B ⇒ 403; repartidor A opera la ruta de B ⇒ 403. |
| S5 | **DEBEN** quedar detrás de autenticación los archivos y evidencias (fotos y firmas de entrega). | GET `/evidencias/...` sin token ⇒ 401. |
| S6 | **DEBEN** inyectarse secreto, issuer y audience con las mismas variables (`JWT_SECRET`, `JWT_ISSUER`, `JWT_AUDIENCE`) en el gateway y en los seis servicios. **Ningún secreto se versiona ni tiene valor por defecto**: el JWT, las credenciales del broker (`RABBITMQ_USER`, `RABBITMQ_PASSWORD`), la contraseña de cada base y las de los usuarios demo del gateway salen del `.env` de cada servicio (sin versionar; `.env.example` solo trae marcadores), y el compose o el servicio fallan al arrancar si falta uno. `JWT_ISSUER` y `JWT_AUDIENCE` **no son secretos**: tienen valor por defecto (`nurtricenter-gateway`, `nurtricenter-api`) en el compose y en la configuración, deben ser iguales en el gateway y en los seis servicios y el `.env` puede sobrescribirlos. La URL o cadena de conexión de la base (lleva la contraseña) no tiene valor por defecto: sin ella el servicio no arranca. Solo `appsettings.Development.json` (JWT y broker) y los tests llevan valores, marcados como de desarrollo o de prueba. | `docker compose config` sin `.env` ⇒ error por la falta de secretos (no de issuer ni audience); el servicio sin secreto o sin credenciales del broker (`RabbitMq:UserName`/`Password`) no arranca. |
| S7 | **DEBERÍA** separarse la emisión de tokens del gateway. Hoy se mantiene en el gateway como decisión de alcance. | — |
| S8 | **DEBE** exigir autenticación por defecto cada servicio: en .NET, una `FallbackPolicy` con usuario autenticado; solo `/health` (y los endpoints de solo test) son anónimos. Un token con más de un `rol` no tiene ningún rol: todo endpoint con roles responde 403 `ACCESO_DENEGADO`. | Sin token ⇒ 401; `rol` en lista ⇒ 403. |

## 5. Descubrimiento y salud

| Id | Regla | Verificación |
|---|---|---|
| H1 | **DEBE** registrarse cada servicio en Consul con el nombre que usa el gateway y un check HTTP sobre `/health`, y comprobar periódicamente su registro para rehacerlo si Consul lo perdió. | UI de Consul: 6 servicios en *passing*. |
| H2 | **DEBE** comprobar `/health` la base de datos y el broker (un `/health` estático engaña a Consul). Es anónimo y responde 200 o 503 con un único formato: `{"estado":"DISPONIBLE"\|"NO_DISPONIBLE","componentes":[{"nombre":"baseDeDatos","estado":"DISPONIBLE"},{"nombre":"broker","estado":"NO_DISPONIBLE"}]}`, sin descripciones ni excepciones (el gateway usa `consul` en lugar de `baseDeDatos`). | Detener la base o el broker ⇒ 503 y el servicio pasa a *critical*. |
| H3 | **DEBERÍA** propagarse un **`X-Correlation-Id`** de punta a punta. (1) El gateway lo acepta si cumple `^[A-Za-z0-9._-]{1,64}$`; si falta o no cumple, genera un GUID (nunca rechaza la petición) y lo reenvía al servicio. (2) Cada servicio hace lo mismo con la cabecera que recibe (acceso directo incluido) y lo devuelve en la respuesta, también en los errores. (3) Cada fila de outbox guarda `correlation_id` (el del contexto; sin contexto, uno nuevo) y el relay lo publica como propiedad AMQP `correlation_id`; una fila anterior sin valor sale con su `message_id`. (4) El consumidor toma `correlation_id` del mensaje (si falta, su `message_id`) como contexto del manejador: los eventos que emite lo heredan. (5) Un job programado que escribe en el outbox abre un id nuevo por ejecución. (6) Los logs de la petición y del mensaje lo incluyen. | Una petición con `X-Correlation-Id: X` ⇒ la respuesta trae `X` y `docker compose logs \| grep X` la sigue por gateway, productor y consumidores. |

## 6. Clean Code y tests

| Id | Regla | Verificación |
|---|---|---|
| K1 | **DEBEN** tomarse del lenguaje ubicuo del caso, de forma consistente entre servicios, los nombres de dominio (Paciente, Evaluación, Plan, Calendario de entrega, Orden de producción, Paquete, Ruta). | Glosario contra el código. |
| K2 | **NO DEBEN** fijarse en el código constantes que deciden negocio: un tipo, estado o duración viene del input o del modelo. Excepción vigente: la zona y la ciudad por defecto de `paquetes.listos` (D6). | `grep "const string"` en los handlers. |
| K3 | **DEBE** haber un único handler o caso de uso por acción, y ninguna dependencia muerta sin documentar su motivo. | Compose y registro en DI. |
| K4 | **DEBE** cubrirse con tests: cada invariante con un test unitario, cada evento publicado o consumido con un test de contrato, y el Outbox y el Inbox con al menos un test de integración por servicio. Tests AAA, un comportamiento por test, fechas fijas; aserciones con `Assert` de xUnit (nunca FluentAssertions) o `assert` de pytest; la integración corre contra una base real, nunca en memoria. | Conteo de tests por categoría. |
| K5 | **DEBEN** referenciarse las recetas compartidas entre planes por Id del catálogo. Si se copian como *snapshot*, se documenta como decisión. | Modelo del plan. |

## 7. Fuera de alcance (decisiones conscientes)

- **No se migran los payloads de los eventos a un único estilo de nombres** (M7): rompería contratos que hoy funcionan entre equipos. Las respuestas HTTP sí son camelCase (A5).
- **No se cambia el ruteo fijo del gateway** por rutas automáticas desde Consul: el actual es explícito y funciona.
- **No se reemplaza RabbitMQ.Client ni aio-pika** por MassTransit u otra librería: el patrón ya está resuelto en ambos stacks.
